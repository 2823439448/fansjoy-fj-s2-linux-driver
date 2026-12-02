obj-m += fans_joy_s2.o

KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
PWD := $(CURDIR)

all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules

clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean

install:
	sudo install -D -m 0644 fans_joy_s2.ko /lib/modules/$(KVER)/extra/fans_joy_s2.ko
	sudo depmod -a

load:
	sudo modprobe fans_joy_s2

unload:
	sudo rmmod fans_joy_s2

.PHONY: all clean install load unload
