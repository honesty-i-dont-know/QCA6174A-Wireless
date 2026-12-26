#pragma once

#include "QCAHTTRx.hpp"
#include <string.h>

// Adapted from Ath10kMac acceptSecureRX and the local Ath10k-TKIP patch.
// Firmware checks integrity. Host sequence numbers belong to the whole MPDU.
// The caller serializes key changes and completed RX chains under fEventLock.
namespace QCARxReplay {
using namespace QCAHTTRx;

class Window {
    uint64_t pair[17] = {}, group[17] = {};
    uint8_t index = 0;
    bool ready = false, tkip = false, continuation = false;
    uint16_t peer = 0;
    uint8_t vdev = 0;

public:
    void clear() { *this = Window{}; }

    void installGroup(uint8_t keyIndex, bool isTkip, const uint8_t *rsc, bool sameKey)
    {
        const uint64_t floor = read32(rsc) | (uint64_t(read16(rsc + 4)) << 32);
        for (auto &last : group)
            if (!sameKey || last < floor) last = floor;
        index = keyIndex;
        tkip = isTkip;
        ready = true;
        continuation = false;
    }

    void suspendGroup() { ready = continuation = false; }

    bool accept(const Payload &p, const uint8_t *bssid)
    {
        const bool follows = continuation && peer == p.peer && vdev == p.vdev;
        continuation = false;
        if (!p.encrypted || !p.descriptor) return false;
        if (!p.isFirstMsdu) {
            continuation = follows && !p.isLastMsdu;
            return follows;
        }
        // QCA6174 rx_desc_v1 has a 64-byte original header at offset 236.
        static_assert(kPayloadOffset == 300, "unexpected HTT RX descriptor");
        const auto *d = p.descriptor;
        const auto *h = d + 236;
        const uint16_t fc = read16(h);
        const uint32_t info = read32(d + 12);
        if (!(info & (1U << 13)) || (fc & 0x470f) != 0x4208 ||
            (read16(h + 22) & 15) || memcmp(h + 10, bssid, 6)) return false;

        const bool multicast = (h[4] & 1) != 0;
        const bool useTkip = multicast && tkip;
        if ((multicast && !ready) || (info >> 28) != (useTkip ? 4U : 6U)) return false;
        const bool qos = (fc & 0x80) != 0;
        const unsigned tid = qos ? h[24] & 15 : 16;
        const auto *iv = h + (qos ? ((fc & 0x8000) ? 32 : 28) : 24);
        if (!(iv[3] & 0x20) || (iv[3] >> 6) != (multicast ? index : 0)) return false;
        uint64_t pn = read32(d + 16) | (uint64_t(read16(d + 20)) << 32);
        if (useTkip) {
            // TKIP stores TSC1, WEPSeed, TSC0, flags, then TSC2..5.
            if (iv[1] != ((iv[0] | 0x20) & 0x7f)) return false;
            pn = iv[2] | (uint64_t(iv[0]) << 8) | (uint64_t(read32(iv + 4)) << 16);
        }
        uint64_t &last = multicast ? group[tid] : pair[tid];
        if (!pn || pn <= last) return false;
        last = pn;
        peer = p.peer;
        vdev = p.vdev;
        continuation = !p.isLastMsdu;
        return true;
    }
};
}
