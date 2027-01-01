// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"encoding/binary"
	"net"
	"syscall"
)

// Linux can still choose an explicit oif on a link with no route.
// Demand a live default in the Wi-Fi policy table before making a new connection.
// SO_BINDTODEVICE on each socket remains effective if the route changes later.
func ready() bool {
	nic, err := net.InterfaceByName(tunnel)
	if err != nil || nic.Flags&net.FlagUp == 0 {
		return false
	}
	dump, err := syscall.NetlinkRIB(syscall.RTM_GETROUTE, syscall.AF_INET)
	if err != nil {
		return false
	}
	msgs, err := syscall.ParseNetlinkMessage(dump)
	if err != nil {
		return false
	}
	for _, m := range msgs {
		if m.Header.Type != syscall.RTM_NEWROUTE || len(m.Data) < syscall.SizeofRtMsg ||
			m.Data[0] != syscall.AF_INET || m.Data[1] != 0 || m.Data[7] != syscall.RTN_UNICAST {
			continue
		}
		table := uint32(m.Data[4])
		var dev uint32
		attrs, err := syscall.ParseNetlinkRouteAttr(&m)
		if err != nil {
			continue
		}
		for _, a := range attrs {
			if len(a.Value) < 4 {
				continue
			}
			switch a.Attr.Type {
			case syscall.RTA_OIF:
				dev = binary.NativeEndian.Uint32(a.Value)
			case syscall.RTA_TABLE:
				table = binary.NativeEndian.Uint32(a.Value)
			}
		}
		if table == 42153 && dev == uint32(nic.Index) {
			return true
		}
	}
	return false
}
