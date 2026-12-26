/* SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Resident-driver policy for the QCA Rome uploader: when to (re)run
 * qca_rome_setup(), how often to retry, and what to do across system
 * sleep/wake and hot-unplug. Pure C, no I/O, so the kext and the host tests
 * run exactly the same decisions.
 *
 * The kext feeds events (start, timer fired, power off/on, terminate) and
 * setup results in; the policy answers with what to do next: run the setup
 * now, arm the timer for N ms, or nothing. One timer, one setup at a time.
 *
 * Measured on the Helios 300 under Linux (kexts/bluetooth/evidence/): the
 * chip keeps its rampatch across a warm reboot, a USB port reset, a
 * deauthorize/authorize cycle and a USB port power-off; it loses it on a cold
 * boot and after a firmware crash. So a setup run on every start and every
 * wake is cheap when nothing was lost (four control reads, no download) and
 * repairs the controller when something was.
 */
#ifndef QCA_LIFECYCLE_H
#define QCA_LIFECYCLE_H

#include <stdint.h>

#include "qca_rome.h"

#ifdef __cplusplus
extern "C" {
#endif

#define QCA_LIFE_START_DELAY_MS   10u   /* leave start() before doing I/O     */
#define QCA_REATTACH_DELAY_MS 1u
#define QCA_HANDOFF_DELAY_MS  250u
#define QCA_HANDOFF_LIMIT     5u
#define QCA_LIFE_WAKE_DELAY_MS    800u  /* let the bus settle after wake      */
#define QCA_LIFE_RETRY_BASE_MS    250u  /* 250, 500, 1000 ms between retries  */
#define QCA_LIFE_MAX_ATTEMPTS     4u    /* per start / per wake               */

typedef enum qca_life_state {
    QCA_LS_PENDING = 0,  /* a setup run is due (timer armed or waiting power) */
    QCA_LS_RUNNING,      /* setup in progress                                 */
    QCA_LS_READY,        /* last run succeeded                                */
    QCA_LS_SLEEPING,     /* powered off; re-check on wake                     */
    QCA_LS_FAILED,       /* gave up until the next wake                       */
    QCA_LS_DEAD,         /* permanent error: one attempt per wake, else none  */
    QCA_LS_GONE          /* terminated (unplug / unload): ignore everything   */
} qca_life_state;

typedef enum qca_life_event {
    QCA_EV_START = 0,
    QCA_EV_TIMER,
    QCA_EV_POWER_OFF,
    QCA_EV_POWER_ON,
    QCA_EV_TERMINATE
} qca_life_event;

typedef struct qca_life_action {
    int      run_setup;     /* call qca_rome_setup() now, then qca_life_result */
    int      cancel_timer;  /* cancel a pending timer                          */
    uint32_t arm_timer_ms;  /* arm the timer (0 = do not arm)                  */
} qca_life_action;

typedef struct qca_life {
    qca_life_state state;
    int      powered;
    uint32_t attempts;      /* attempts in the current start/wake round */
    uint32_t runs;          /* total setup runs                         */
    uint32_t successes;
    uint32_t wakes;
    int      recheck;       /* slept and woke while a run was in progress */
    qca_err  last_err;
} qca_life;

/* A new instance may follow USB power loss with no PM wake callback. */
static inline int qca_same_port(uint32_t port, uint32_t last_ready)
{
    return port != 0 && port == last_ready;
}

/* Only a fresh instance at a known returning location may run inline.
 * Give the first attempt a shared transfer budget. Zero never goes to USB
 * (some APIs interpret zero as an infinite timeout). */
#define QCA_EARLY_BUDGET_MS 1200u
static inline int qca_early_allowed(const qca_life *l, int returning, int async_only,
                                    int safe_context, int active)
{
    return returning && !async_only && safe_context && active && l->powered &&
           !l->runs && !l->wakes && l->state == QCA_LS_PENDING;
}

static inline uint32_t qca_transfer_budget(uint32_t requested, uint64_t elapsed_ms)
{
    if (elapsed_ms >= QCA_EARLY_BUDGET_MS) return 0;
    uint32_t left = QCA_EARLY_BUDGET_MS - (uint32_t)elapsed_ms;
    return requested < left ? requested : left;
}

static inline uint32_t qca_fallback_delay(qca_err result, int interface_missing,
                                          uint32_t scheduled)
{
    if (!scheduled) return 0;
    return interface_missing && result == QCA_ERR_PREPARE_DOWNLOAD ?
           QCA_LIFE_START_DELAY_MS : scheduled;
}

/* Parent open state is diagnostic only. Either open interface vetoes a repost.
 * A missing interface is unknown. Require two consecutive complete idle samples. */
typedef struct qca_handoff {
    unsigned checks, idle, requested;
} qca_handoff;

typedef enum {
    QCA_HANDOFF_STOP, QCA_HANDOFF_WAIT, QCA_HANDOFF_POST,
    QCA_HANDOFF_OPEN, QCA_HANDOFF_MISSING, QCA_HANDOFF_TIMEOUT
} qca_handoff_action;

static inline qca_handoff_action qca_handoff_step(qca_handoff *h, const qca_life *l,
    int active, int enabled, unsigned present, unsigned opened)
{
    if (!active || !l->powered || l->state != QCA_LS_READY || !l->successes ||
        l->wakes || h->checks >= QCA_HANDOFF_LIMIT)
        return QCA_HANDOFF_STOP;
    ++h->checks;
    if (opened & 3u)
        return QCA_HANDOFF_OPEN;
    h->idle = (present & 3u) == 3u ? h->idle + 1u : 0;
    if (h->checks == QCA_HANDOFF_LIMIT)
        return h->idle ? QCA_HANDOFF_TIMEOUT : QCA_HANDOFF_MISSING;
    if (enabled && !h->requested && h->idle >= 2u) {
        h->requested = 1;
        return QCA_HANDOFF_POST;
    }
    return QCA_HANDOFF_WAIT;
}

void qca_life_init(qca_life *l);
qca_life_action qca_life_on_event(qca_life *l, qca_life_event ev);
/* Report the outcome of a run the policy asked for (run_setup was set). */
qca_life_action qca_life_on_result(qca_life *l, qca_err err);
/* A wake check found the device held by another client (bluetoothd): it is in
 * use, so there was nothing to check. Neither a success nor a failure. */
qca_life_action qca_life_on_skipped(qca_life *l);

const char *qca_life_state_name(qca_life_state s);

#ifdef __cplusplus
}
#endif

#endif /* QCA_LIFECYCLE_H */
