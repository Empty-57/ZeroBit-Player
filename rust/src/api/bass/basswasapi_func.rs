use crate::api::bass::bass_type::*;

#[repr(C)]
#[derive(Default)]
pub(crate) struct BASS_WASAPI_INFO {
    pub(crate) initflags: DWORD,
    pub(crate) freq: DWORD,
    pub(crate) chans: DWORD,
    pub(crate) format: DWORD,
    pub(crate) buflen: DWORD,
    pub(crate) volmax: FLOAT,
    pub(crate) volmin: FLOAT,
    pub(crate) volstep: FLOAT,
}

pub(crate) type BASS_WASAPI_GetInfo = unsafe extern "C" fn(info: *mut BASS_WASAPI_INFO) -> BOOL;

pub(crate) type WASAPIPROC =
    Option<unsafe extern "C" fn(buffer: *mut VOID, length: DWORD, user: *mut VOID) -> DWORD>;

pub(crate) const WASAPIPROC_BASS: *mut WASAPIPROC = -1isize as *mut WASAPIPROC;

pub(crate) extern "C" fn dummy_wasapi_proc(
    _buffer: *mut VOID,
    _length: DWORD,
    _user: *mut VOID,
) -> DWORD {
    // 不做任何处理，返回 0 表示“没有写入数据”
    0
}

pub(crate) type BASS_WASAPI_Init = unsafe extern "C" fn(
    device: INT,           // -1 = 默认设备
    freq: DWORD,           //输出采样率(hz): 0 与设备一致，或者指定采样率
    chans: DWORD,          //声道
    flags: DWORD,          //初始化选项标志 独占: BASS_WASAPI_EXCLUSIVE | BASS_WASAPI_AUTOFORMAT
    buffer: FLOAT,         // 缓冲区秒数
    period: FLOAT,         // 设备周期（0 = 默认）
    proc: *mut WASAPIPROC, // 回调指针，或 NULL
    user: *mut VOID,       // 回调用户参数
) -> BOOL;

pub(crate) type BASS_WASAPI_GetData =
    unsafe extern "C" fn(buffer: *mut VOID, length: DWORD) -> DWORD;

pub(crate) type BASS_WASAPI_Start = unsafe extern "C" fn() -> BOOL;

pub(crate) type BASS_WASAPI_Free = unsafe extern "C" fn() -> BOOL;

pub(crate) type BASS_WASAPI_Stop = unsafe extern "C" fn(reset: BOOL) -> BOOL;

pub(crate) type BASS_WASAPI_IsStarted = unsafe extern "C" fn() -> BOOL;

#[repr(C)]
pub(crate) struct BASS_WASAPI_DEVICEINFO {
    pub(crate) name: *const CHAR,
    pub(crate) id: *const CHAR,
    pub(crate) type_: DWORD,
    pub(crate) flags: DWORD,
    pub(crate) minperiod: FLOAT,
    pub(crate) defperiod: FLOAT,
    pub(crate) mixfreq: DWORD,
    pub(crate) mixchans: DWORD,
}

pub(crate) type BASS_WASAPI_GetDeviceInfo = unsafe extern "C" fn(device:DWORD,info:*mut BASS_WASAPI_DEVICEINFO) -> BOOL;

pub(crate) type BASS_WASAPI_SetDevice = unsafe extern "C" fn(device: DWORD) -> BOOL;