//go:build cgo

package main

/*
#include <stdlib.h>
*/
import "C"
import "unsafe"

//export MuseProxyStart
func MuseProxyStart(configJSON *C.char) *C.char {
	if configJSON == nil {
		return C.CString("empty config pointer")
	}
	if err := startCore(C.GoString(configJSON)); err != nil {
		return C.CString(err.Error())
	}
	return C.CString("")
}

//export MuseProxyStop
func MuseProxyStop() {
	stopCore()
}

//export MuseProxyIsRunning
func MuseProxyIsRunning() C.int {
	if isCoreRunning() {
		return 1
	}
	return 0
}

//export MuseProxyValidateConfig
func MuseProxyValidateConfig(configJSON *C.char) *C.char {
	if configJSON == nil {
		return C.CString("empty config pointer")
	}
	if err := validateConfig(C.GoString(configJSON)); err != nil {
		return C.CString(err.Error())
	}
	return C.CString("")
}

//export MuseProxyTestOutbound
func MuseProxyTestOutbound(outboundJSON *C.char, timeoutMs C.int) *C.char {
	if outboundJSON == nil {
		return C.CString(`{"success":false,"error":"empty outbound pointer"}`)
	}
	return C.CString(testSingleOutbound(C.GoString(outboundJSON), int(timeoutMs)))
}

//export MuseProxyFree
func MuseProxyFree(ptr *C.char) {
	if ptr != nil {
		C.free(unsafe.Pointer(ptr))
	}
}

func main() {}
