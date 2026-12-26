#pragma once

namespace QCALinkQuality {
// Tahoe LQM values, following the Helios 300 AirportAth10k RSSI bands.
// A missing signal sample on a connected link must not mark it powered off.
constexpr int metric(bool up, int rssi)
{
    return !up ? -2 : (rssi >= 0 || rssi < -127) ? 50 :
           rssi >= -70 ? 100 : rssi >= -85 ? 50 : 20;
}
}
