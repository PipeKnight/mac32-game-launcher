// Compile with -I<patched mac32>/src and link AppKit, GameController and IOKit.
// Exercise the same synthetic HID callbacks as the guest, without a physical pad.
#import "dirt3_gamepad.m"
#include <assert.h>

int verbose;
static bool dirt3;
int dirt3_version_patch_active(void) { return dirt3; }

static int buttons[16], axes[58], changes;

static void receive(void *context, IOReturn status, void *sender, IOHIDValueRef value)
{
    assert(status == kIOReturnSuccess && sender == DEVICE);
    IOHIDElementRef element = dirt3_gamepad_value_element(value);
    assert(dirt3_gamepad_element_device(element) == DEVICE);
    uint32_t page = dirt3_gamepad_element_usage_page(element);
    uint32_t usage = dirt3_gamepad_element_usage(element);
    assert((page == 9 && usage > 0 && usage < 16) || (page == 1 && usage >= 48 && usage <= 57));
    (page == 9 ? buttons : axes)[usage] = (int)dirt3_gamepad_value_integer(value);
    ++changes;
}

static int property(CFStringRef key)
{
    return [(NSNumber *)dirt3_gamepad_property(DEVICE, key) intValue];
}

int main(void)
{
    @autoreleasepool {
        IOHIDManagerRef manager = IOHIDManagerCreate(NULL, 0);
        assert(manager);
        setenv("MAC32_GRID_COMPAT_INPUT", "1", 1);
        setenv("MAC32_DISPLAY_MODE_POLICY", "grid2", 1);
        assert(!use_bridge(manager));
        setenv("MAC32_DISPLAY_MODE_POLICY", "grid", 1);
        unsetenv("MAC32_GRID_COMPAT_INPUT");
        assert(!use_bridge(manager));
        setenv("MAC32_GRID_COMPAT_INPUT", "1", 1);
        dirt3_gamepad_input(manager, receive, NULL);
        assert(bridge.grid && bridge.timer);
        assert(property(CFSTR(kIOHIDVendorIDKey)) == 0x045e);
        assert(property(CFSTR(kIOHIDProductIDKey)) == 0x028e);
        assert(property(CFSTR(kIOHIDLocationIDKey)) != 0);

        GCController *controller = GCController.controllerWithExtendedGamepad;
        assert(!grid_supports_controller(controller));
        GCExtendedGamepad *pad = controller.extendedGamepad;
        [pad.buttonA setValue:1];
        [pad.buttonMenu setValue:1];
        [pad.dpad setValueForXAxis:-1 yAxis:1];
        [pad.leftThumbstick setValueForXAxis:-1 yAxis:1];
        [pad.rightThumbstick setValueForXAxis:1 yAxis:-1];
        [pad.leftTrigger setValue:0.5];
        [pad.rightTrigger setValue:1];
        deliver_input(pad);
        assert(changes == 20 && buttons[1] && !buttons[2] && !buttons[3] && buttons[9]);
        assert(buttons[12] && !buttons[13] && buttons[14] && !buttons[15]);
        assert(axes[48] == -32767 && axes[49] == -32767 && axes[51] == 32767 && axes[52] == 32767);
        assert(axes[50] == 128 && axes[53] == 255);
        deliver_input(pad);
        assert(changes == 20);
        deliver_input(nil);
        for (int i = 1; i < 16; ++i) assert(!buttons[i]);
        for (int i = 48; i <= 53; ++i) assert(!axes[i]);
        dirt3_gamepad_close(manager);
        assert(!bridge.timer && !bridge.manager && !bridge.grid);

        // DiRT 3 still uses unsigned sticks, a hat and a different button order.
        unsetenv("MAC32_GRID_COMPAT_INPUT");
        setenv("MAC32_DISPLAY_MODE_POLICY", "dirt3", 1);
        dirt3 = true;
        changes = 0;
        dirt3_gamepad_input(manager, receive, NULL);
        assert(!bridge.grid && property(CFSTR(kIOHIDVendorIDKey)) == DIRT3_GAMEPAD_VENDOR);
        deliver_input(pad);
        assert(changes == 17 && !buttons[1] && buttons[2] && buttons[10]);
        assert(axes[48] == 0 && axes[50] == 255 && axes[51] == 128 && axes[52] == 255 && axes[57] == 7);
        deliver_input(nil);
        assert(axes[48] == 128 && axes[57] == 8);
        dirt3_gamepad_close(manager);
        CFRelease(manager);
        puts("GRID Xbox and DiRT 3 gamepad checks passed.");
    }
}
