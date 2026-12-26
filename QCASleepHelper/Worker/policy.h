#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    bool sleeping, pending, awake, requested;
    uint32_t port;
    uint64_t instance;
    double start, stable, sent;
} Policy;

typedef struct {
    uint32_t port;
    uint64_t instance;
    bool ready;
} Loader;

typedef enum { Idle, Disable, Enable, AlreadyOn, Restored, Expired, Unverified } Action;

// An off user preference never grants permission to switch Bluetooth on.
// Carry our own pending restore through a second sleep during DarkWake.
static inline Action sleepEvent(Policy *p, Loader device, int power) {
    if (p->sleeping) return Idle;
    p->sleeping = true;
    p->awake = false;
    p->requested = false;
    p->instance = 0;
    if (power == 1) {
        p->pending = device.ready && device.port && device.instance;
        p->port = device.port;
        return p->pending ? Disable : Idle;
    }
    return Idle;
}

static inline void wakeEvent(Policy *p) {
    p->sleeping = false;
}

static inline Action tick(Policy *p, Loader device, int power, bool display, double now, double delay) {
    if (!p->pending || p->sleeping) return Idle;
    if (power == 1) {
        p->pending = false;
        return p->requested ? Restored : AlreadyOn;
    }
    if (p->requested) {
        if (now - p->sent < 8) return Idle;
        p->pending = false;
        return Unverified;
    }
    if (!display) {
        p->instance = 0;
        return Idle;
    }
    if (!p->awake) {
        p->awake = true;
        p->start = now;
    }
    if (now - p->start >= 60) {
        p->pending = false;
        return Expired;
    }
    if (!device.ready || !device.instance || device.port != p->port) {
        p->instance = 0;
        return Idle;
    }
    if (device.instance != p->instance) {
        p->instance = device.instance;
        p->stable = now;
    }
    if (power != 0 || now - p->stable < delay) return Idle;
    p->requested = true;
    p->sent = now;
    return Enable;
}
