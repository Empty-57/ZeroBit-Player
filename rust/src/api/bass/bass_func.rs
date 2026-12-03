use std::ptr::null;
use crate::api::bass::bass_type::*;

pub(crate) type BASS_Init = unsafe extern "C" fn(
    device: INT,         //要打开的音频设备编号，-1 表示使用系统默认设备
    freq: DWORD,         //输出采样率(hz)
    flags: DWORD,        //初始化选项标志，可按位或组合，0默认
    win: HWND,           //窗口句柄（HWND）
    dsguid: *mut VOID,   //DirectSound 设备的 GUID 指针。通常传 NULL 使用默认设备；
) -> BOOL;

pub(crate) type BASS_Start = unsafe extern "C" fn() -> BOOL;

pub(crate) type BASS_ChannelIsActive = unsafe extern "C" fn(handle: DWORD) -> DWORD;

pub(crate) type BASS_StreamCreateFile = unsafe extern "C" fn(
    filetype: DWORD, //文件类型
    file: *const VOID, //当 mem==0 时，它是一个 C 字符串指针，指向要打开的音频文件路径（char* 或 wchar_t*）当 mem!=0 时，它是一个指向内存数据首地址的指针（BYTE*），BASS 会从这段内存创建流。
    offset: QWORD,     //从文件或内存开头跳过的字节数，默认0
    length: QWORD,     //要包含在流中的字节长度。
    flags: DWORD,      //创建流时的选项
) -> HSTREAM;

pub(crate) type BASS_ChannelGetAttribute = unsafe extern "C" fn(
    handle: DWORD,    // 通道句柄（HSTREAM、HMUSIC 等）
    attrib: DWORD,       // 属性标志，如 BASS_ATTRIB_VOL
    value: *mut FLOAT,   // 值：0.0 — 1.0 之间
) -> BOOL;

pub(crate) type BASS_ChannelSetAttribute =
    unsafe extern "C" fn(handle: DWORD, attrib: DWORD, value: FLOAT) -> BOOL;

pub(crate) type BASS_ChannelSlideAttribute =
    unsafe extern "C" fn(handle: DWORD, attrib: DWORD, value: FLOAT, time: DWORD) -> BOOL;

pub(crate) type BASS_ChannelPlay = unsafe extern "C" fn(handle: DWORD, restart: BOOL) -> BOOL;
pub(crate) type BASS_ChannelPause = unsafe extern "C" fn(handle: DWORD) -> BOOL;
pub(crate) type BASS_ChannelStop = unsafe extern "C" fn(handle: DWORD) -> BOOL;
pub(crate) type BASS_ChannelFree = unsafe extern "C" fn(handle: DWORD) -> BOOL;
pub(crate) type BASS_StreamFree = unsafe extern "C" fn(handle: HSTREAM) -> BOOL;
pub(crate) type BASS_Free = unsafe extern "C" fn() -> BOOL;
pub(crate) type BASS_ErrorGetCode = unsafe extern "C" fn() -> INT;

pub(crate) type BASS_ChannelGetLength =
    unsafe extern "C" fn(handle: DWORD, mode: DWORD) -> QWORD;

pub(crate) type BASS_ChannelGetPosition =
    unsafe extern "C" fn(handle: DWORD, mode: DWORD) -> QWORD;

pub(crate) type BASS_ChannelSetPosition =
    unsafe extern "C" fn(handle: DWORD, pos: QWORD, mode: DWORD) -> BOOL;

pub(crate) type BASS_ChannelBytes2Seconds =
    unsafe extern "C" fn(handle: DWORD, pos: QWORD) -> DOUBLE;

pub(crate) type BASS_ChannelSeconds2Bytes =
    unsafe extern "C" fn(handle: DWORD, pos: DOUBLE) -> QWORD;

pub(crate) type SYNCPROC =
    Option<unsafe extern "C" fn(handle: HSYNC, channel: DWORD, data: DWORD, user: *mut VOID)>;

pub(crate) type BASS_ChannelSetSync = unsafe extern "C" fn(
    handle: DWORD,
    sync_type: DWORD,
    param: QWORD,
    proc: SYNCPROC,
    user: *mut VOID,
) -> HSYNC;

pub(crate) type BASS_ChannelRemoveSync =
    unsafe extern "C" fn(handle: DWORD, sync: HSYNC) -> BOOL;

pub(crate) type BASS_PluginLoad = unsafe extern "C" fn(
    file: *const CHAR, // const char *
    flags: DWORD,      // DWORD
) -> HPLUGIN;

pub(crate) type BASS_ChannelSetFX =
    unsafe extern "C" fn(handle: DWORD, type_: DWORD, priority: INT) -> HFX;

pub(crate) type BASS_FXSetParameters =
    unsafe extern "C" fn(handle: HFX, params: *const VOID) -> BOOL;

#[repr(C)]
#[derive(Default)]
pub(crate) struct BASS_DX8_PARAMEQ {
    pub(crate) fCenter: FLOAT,
    pub(crate) fBandwidth: FLOAT,
    pub(crate) fGain: FLOAT,
}

pub(crate) type BASS_ChannelGetData =
    unsafe extern "C" fn(handle: DWORD, buffer: *mut VOID, length: DWORD) -> DWORD;


#[repr(C)]
pub(crate) struct BASS_DEVICEINFO{
  pub(crate) name:*const CHAR,
  pub(crate) driver:*const CHAR,
  pub(crate) flags:DWORD
}


pub(crate) type BASS_GetDeviceInfo =
    unsafe extern "C" fn(device:DWORD ,  info: *mut BASS_DEVICEINFO ) -> BOOL;


pub(crate) type BASS_SetConfig =
    unsafe extern "C" fn(option:DWORD ,  value: DWORD ) -> BOOL;

pub(crate) type BASS_SetDevice = unsafe extern "C" fn(device: DWORD) -> BOOL;

pub(crate) type BASS_GetDevice = unsafe extern "C" fn() -> DWORD;

pub(crate) type BASS_ChannelSetDevice =
    unsafe extern "C" fn(handle: DWORD, device: DWORD) -> BOOL;
