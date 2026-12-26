#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <dlfcn.h>
#import <sys/file.h>
#import <unistd.h>
#import "policy.h"

#define VERSION "0.1.0"
static int (*getPower)(void);
static void (*setPower)(int);
static Policy policy;
static io_connect_t root;
static bool live;
static int delaySeconds = 10;

static NSNumber *number(io_registry_entry_t entry, NSString *key) {
    id obj = CFBridgingRelease(IORegistryEntryCreateCFProperty(entry, (__bridge CFStringRef)key, NULL, 0));
    return [obj isKindOfClass:NSNumber.class] ? obj : nil;
}

static Loader findLoader(void) {
    Loader result = {0};
    io_iterator_t it = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("QCARomePatchRAM"), &it)
        != KERN_SUCCESS) return result;
    io_service_t service;
    while ((service = IOIteratorNext(it))) {
        io_registry_entry_t parent;
        if (IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS) {
            if (number(parent, @"idVendor").unsignedIntValue == 0x0cf3 &&
                number(parent, @"idProduct").unsignedIntValue == 0xe007) {
                id state = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR("State"), NULL, 0));
                result.port = number(parent, @"locationID").unsignedIntValue;
                IORegistryEntryGetRegistryEntryID(service, &result.instance);
                result.ready = [@"ready" isEqual:state];
            }
            IOObjectRelease(parent);
        }
        IOObjectRelease(service);
        if (result.instance) break;
    }
    IOObjectRelease(it);
    return result;
}

static bool screenOn(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    if (display != kCGNullDirectDisplay && CGDisplayIsActive(display))
        return !CGDisplayIsAsleep(display);
    io_service_t wrangler = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IODisplayWrangler"));
    if (!wrangler) return false;
    NSDictionary *pm = CFBridgingRelease(IORegistryEntryCreateCFProperty(wrangler, CFSTR("IOPowerManagement"), NULL, 0));
    IOObjectRelease(wrangler);
    return [pm[@"CurrentPowerState"] intValue] == 4;
}

static void powerEvent(void *context, io_service_t service, natural_t message, void *arg) {
    @autoreleasepool {
        intptr_t token = (intptr_t)arg;
        switch (message) {
        case kIOMessageCanSystemSleep:
            IOAllowPowerChange(root, token);
            break;
        case kIOMessageSystemWillSleep: {
            uint64_t began = clock_gettime_nsec_np(CLOCK_MONOTONIC);
            // Independent deadline even if the private Bluetooth call stalls.
            if (live) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                               dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    IOAllowPowerChange(root, token);
                });
            } else IOAllowPowerChange(root, token);
            Loader d = findLoader();
            int power = live ? getPower() : 1;
            if (live && clock_gettime_nsec_np(CLOCK_MONOTONIC)-began > NSEC_PER_SEC) {
                NSLog(@"late power read, skipping off");
                power = -1;
            }
            Action action = sleepEvent(&policy, d, power);
            NSLog(@"will-sleep power=%d ready=%d port=%08x action=%s", power,d.ready,d.port,
                  action == Disable ? (live ? "request-off" : "would-request-off") : "leave-alone");
            if (action == Disable && live) {
                setPower(0);
                for (int i=0; i<12 && getPower()!=0; i++) usleep(100000);
                NSLog(@"pre-sleep power readback=%d",getPower());
            }
            break;
        }
        case kIOMessageSystemWillNotSleep:
        case kIOMessageSystemHasPoweredOn:
            wakeEvent(&policy);
            NSLog(@"%s pending=%d",message == kIOMessageSystemHasPoweredOn ? "wake" : "cancel",policy.pending);
            break;
        }
    }
}

static void checkWake(CFRunLoopTimerRef timer, void *context) {
    if (!policy.pending || policy.sleeping) return;
    @autoreleasepool {
        bool screen = screenOn();
        if (!screen && !policy.requested) {
            policy.instance = 0;
            return;
        }
        Loader d = findLoader();
        uint64_t previous = policy.instance;
        int power = live ? getPower() : 0;
        // Observe follows a simulated off state without touching the real switch.
        Action action = tick(&policy,d,live ? power : 0,screen,
                             clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9,delaySeconds);
        if (previous != policy.instance && policy.instance)
            NSLog(@"ready instance=0x%llx port=%08x settling %d s",d.instance,d.port,delaySeconds);
        switch (action) {
        case Enable:
            if (live) {
                NSLog(@"request-on");
                setPower(1);
            } else {
                NSLog(@"would-request-on");
                policy.pending = false;
            }
            break;
        case Restored: NSLog(@"power-on confirmed by preference readback"); break;
        case AlreadyOn: NSLog(@"already on, skipping restore"); break;
        case Expired: NSLog(@"restore expired, check Bluetooth manually"); break;
        case Unverified: NSLog(@"power-on unconfirmed, check Bluetooth manually"); break;
        default: break;
        }
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if (argc == 2 && [args[1] isEqual:@"--version"]) { puts(VERSION); return 0; }
        live = argc >= 2 && [args[1] isEqual:@"--run"];
        bool observe = argc >= 2 && [args[1] isEqual:@"--observe"];
        bool status = argc == 2 && [args[1] isEqual:@"--status"];
        if ((live || observe) && argc == 4 && [args[2] isEqual:@"--delay"]) {
            char *end;
            long n = strtol(argv[3],&end,10);
            if (*end || n<1 || n>30) { fputs("Delay must be 1-30 seconds\n",stderr); return 2; }
            delaySeconds = (int)n;
        } else if (!status && (!(live || observe) || argc != 2)) {
            puts("QCARomeSleepHelper " VERSION "\n--version | --status | (--observe | --run) [--delay 1..30]");
            return argc == 1 || (argc == 2 && [args[1] isEqual:@"--help"]) ? 0 : 2;
        }
        if (!getuid() || !geteuid()) { fputs("Use a normal logged-in user session\n",stderr); return 1; }
        Loader d = findLoader();
        NSLog(@"v%s port=%08x instance=0x%llx ready=%d screen=%d",
              VERSION,d.port,d.instance,d.ready,screenOn());
        if (!d.ready || !d.port || !d.instance) {
            fputs("No ready QCA loader\n",stderr); return 1;
        }
        if (status) return 0;
        if (live) {
            NSLog(@"Checking Bluetooth access. macOS may ask for permission.");
            void *bt = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW|RTLD_LOCAL);
            if (bt) {
                getPower = dlsym(bt,"IOBluetoothPreferenceGetControllerPowerState");
                setPower = dlsym(bt,"IOBluetoothPreferenceSetControllerPowerState");
            }
            if (!getPower || !setPower) { fputs("Bluetooth power API unavailable\n",stderr); return 1; }
            int power = getPower();
            NSLog(@"Initial Bluetooth power readback=%d",power);
            if (power != 0 && power != 1) return 1;
        } else NSLog(@"OBSERVE simulates Bluetooth initially on. No power API calls.");
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"QCARomeSleepHelper.lock"];
        int lock = open(path.fileSystemRepresentation,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0600);
        if (lock<0 || flock(lock,LOCK_EX|LOCK_NB)) { perror("Cannot lock helper session"); return 1; }
        IONotificationPortRef port = NULL;
        io_object_t notifier = 0;
        root = IORegisterForSystemPower(NULL,&port,powerEvent,&notifier);
        if (!root || !port) { fputs("Sleep notifications unavailable\n",stderr); return 1; }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(port), kCFRunLoopCommonModes);
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL,CFAbsoluteTimeGetCurrent()+0.5,0.5,0,0,checkWake,NULL);
        CFRunLoopAddTimer(CFRunLoopGetCurrent(),timer,kCFRunLoopCommonModes);
        NSLog(@"%s delay=%ds, Ctrl-C to exit",live ? "LIVE" : "OBSERVE", delaySeconds);
        CFRunLoopRun();
    }
    return 0;
}
