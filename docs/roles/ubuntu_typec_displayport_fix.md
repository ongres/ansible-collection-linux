# ubuntu_typec_displayport_fix

No configurable variables. Ensures the `typec_displayport` kernel module is loaded at boot, fixing USB-C to HDMI/DisplayPort output on systems where the module is not auto-loaded (observed on Ubuntu 25.10+ on one device). Skips gracefully if the module is not available in the running kernel.
