use crate::api::bass::bass_errs::{get_err_info, BASS_ERROR_BUSY, BASS_ERROR_HANDLE};
use crate::api::bass::bass_flags::*;
use crate::api::bass::bass_func::*;
use crate::api::bass::bass_type::{CHAR, DWORD, FALSE, HSYNC, INT, TRUE, VOID};
use crate::api::bass::bassfx_func::*;
use crate::api::bass::basswasapi_func::*;
use crate::frb_generated::StreamSink;
use libloading::{Library, Symbol};
use once_cell::sync::{Lazy, OnceCell};
use std::ffi::{CStr, OsStr};
use std::os::windows::ffi::OsStrExt;
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::Duration;
use std::{env, iter, thread};

pub(crate) mod bass_errs;
pub(crate) mod bass_flags;
pub(crate) mod bass_func;
pub(crate) mod bass_type;
pub(crate) mod bassfx_func;
pub(crate) mod basswasapi_func;

struct BassApi {
    init: Symbol<'static, BASS_Init>,
    get_attr: Symbol<'static, BASS_ChannelGetAttribute>,
    set_attr: Symbol<'static, BASS_ChannelSetAttribute>,
    slide_attr: Symbol<'static, BASS_ChannelSlideAttribute>,
    wasapi_get_info: Symbol<'static, BASS_WASAPI_GetInfo>,
    stream_create: Symbol<'static, BASS_StreamCreateFile>,
    play: Symbol<'static, BASS_ChannelPlay>,
    pause: Symbol<'static, BASS_ChannelPause>,
    stop: Symbol<'static, BASS_ChannelStop>,
    chan_get_data: Symbol<'static, BASS_ChannelGetData>,
    chan_free: Symbol<'static, BASS_ChannelFree>,
    get_len: Symbol<'static, BASS_ChannelGetLength>,
    get_pos: Symbol<'static, BASS_ChannelGetPosition>,
    set_pos: Symbol<'static, BASS_ChannelSetPosition>,
    bytes2sec: Symbol<'static, BASS_ChannelBytes2Seconds>,
    sec2bytes: Symbol<'static, BASS_ChannelSeconds2Bytes>,
    is_active: Symbol<'static, BASS_ChannelIsActive>,
    stream_free: Symbol<'static, BASS_StreamFree>,
    free: Symbol<'static, BASS_Free>,
    error_get_code: Symbol<'static, BASS_ErrorGetCode>,
    wasapi_init: Symbol<'static, BASS_WASAPI_Init>,
    wasapi_free: Symbol<'static, BASS_WASAPI_Free>,
    bass_start: Symbol<'static, BASS_Start>,
    wasapi_start: Symbol<'static, BASS_WASAPI_Start>,
    wasapi_stop: Symbol<'static, BASS_WASAPI_Stop>,
    wasapi_is_started: Symbol<'static, BASS_WASAPI_IsStarted>,
    wasapi_get_data: Symbol<'static, BASS_WASAPI_GetData>,
    plugin_load: Symbol<'static, BASS_PluginLoad>,
    bass_set_sync: Symbol<'static, BASS_ChannelSetSync>,
    fx_tempo_create: Symbol<'static, BASS_FX_TempoCreate>,
    chan_set_fx: Symbol<'static, BASS_ChannelSetFX>,
    fx_set_params: Symbol<'static, BASS_FXSetParameters>,
    get_device_info: Symbol<'static, BASS_GetDeviceInfo>,
    wasapi_get_device_info: Symbol<'static, BASS_WASAPI_GetDeviceInfo>,
    set_device: Symbol<'static, BASS_SetDevice>,
    get_device: Symbol<'static, BASS_GetDevice>,
    chan_set_device: Symbol<'static, BASS_ChannelSetDevice>,
    set_config: Symbol<'static, BASS_SetConfig>,
    stream_handle: u32,
    current_driver: Option<String>,
    path: Option<String>,
    /// 本曲末尾静音点（Sec）。为 None 表示本曲不做静音跳过处理。
    /// 切歌的触发点由它减去当前倍速对应的过渡时长现算，见 [`BassApi::report_end_event`]。
    current_end_sec: Option<f64>,
    /// 本曲的结束事件是否已触发，避免同一首歌重复上报 USER_ENDED
    ended_fired: bool,
}

static BASS_API: Lazy<Mutex<Option<BassApi>>> = Lazy::new(|| Mutex::new(None));

static AUDIO_EVENT: Lazy<Mutex<Option<StreamSink<u32>>>> = Lazy::new(|| Mutex::new(None));

static PROGRESS_LISTEN: Lazy<Mutex<Option<StreamSink<f64>>>> = Lazy::new(|| Mutex::new(None));

static FREQ: AtomicU32 = AtomicU32::new(44100);
static CHANS: AtomicU32 = AtomicU32::new(2);

const WASAPI_BUFFER: f32 = 0.05;

static TARGET_VOLUME: Mutex<f32> = Mutex::new(1.0);
static TARGET_SPEED: Mutex<f32> = Mutex::new(1.0);
static REPLAYGAIN_SCALE: Mutex<f32> = Mutex::new(1.0);
static USE_VOLUME_FADE: AtomicBool = AtomicBool::new(true);

const VOLUME_FADE_DURATION: u32 = 500;

const PLUGIN_NAME: [&str; 8] = [
    "bassflac.dll",
    "bassmidi.dll",
    "basswv.dll",
    "bassopus.dll",
    "bassdsd.dll",
    "bassalac.dll",
    "basswebm.dll",
    "bassape.dll",
];

const BASS_DLL_DIR: &str = "BASSDLL";

const BASE_TICK: f32 = 20.0;

const USER_STOPPED: u32 = 0;
const USER_PLAYING: u32 = 1;
const USER_PAUSED: u32 = 2;
const USER_ENDED: u32 = 3;
// const USER_STALLED: u32 = 3;
// const USER_PAUSED_DEVICE: u32 = 4;

// const F_BANDWIDTH: f32 = 12.0; // range: 1 ~ 36

const F_CENTER: [f32; 10] = [
    80.0, 100.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
]; // range: 80 ~ 16k in Windows

static TARGET_FGAINS: Mutex<[f32; 10]> = Mutex::new([0.0; 10]); // range: -12.0db ~ 12.0db

static EQ_HANDLES: Mutex<[u32; 10]> = Mutex::new([0; 10]);

static PROGRESS_THREAD_RUNNING: AtomicBool = AtomicBool::new(false);

static BASS_LIB: OnceCell<Library> = OnceCell::new();
static WASAPI_LIB: OnceCell<Library> = OnceCell::new();
static FX_LIB: OnceCell<Library> = OnceCell::new();

static WASEXCLUSIVE: AtomicBool = AtomicBool::new(false);

fn notify_state(state: u32) {
    CURRENT_STATE.store(state, Ordering::SeqCst);
    if let Ok(lock) = AUDIO_EVENT.lock() {
        if let Some(sink) = lock.as_ref() {
            let _ = sink.add(state);
        }
    }
}

const ACTION_NONE: usize = 0;
const ACTION_PAUSE: usize = 1;
const ACTION_STOP: usize = 2;
const ACTION_FREE: usize = 3;

static SKIP_SILENCE: AtomicBool = AtomicBool::new(true);
// 静音判定阈值（通常 -50.0dB 到 -60.0dB）
static SILENCE_THRESHOLD_DB: Mutex<f32> = Mutex::new(-50.0);

const MAX_HEAD_SCAN_SECS: f64 = 10.0; // 头部最多扫描前 10 秒
const MAX_TAIL_SCAN_SECS: f64 = 15.0; // 尾部最多扫描后 15 秒

// 记录当前逻辑状态
static CURRENT_STATE: AtomicU32 = AtomicU32::new(USER_STOPPED);

// 当前挂起的淡出动作令牌
static PENDING_ACTION: AtomicUsize = AtomicUsize::new(ACTION_NONE);

static USE_CROSSFADE: AtomicBool = AtomicBool::new(true);
static CROSSFADE_DURATION: AtomicU32 = AtomicU32::new(3000);

/// 播放流世代号，每次 [`BassApi::setup_stream`] 自增。
///
/// sync 回调通过 `user` 指针携带创建时的世代号，回调里比对世代号即可丢弃陈旧事件。
/// 不能用句柄比较代替，BASS 可能会复用
static STREAM_GENERATION: AtomicU64 = AtomicU64::new(0);

/// 正在淡出待销毁的旧流句柄。
///
/// 留多个槽位是为了让快速连续切歌时，上一条还在淡出的流能自然放完，
/// 而不是被下一次切歌立刻 free 掉造成声音突断。
const OUTGOING_SLOTS: usize = 3;
static OUTGOING_STREAMS: [AtomicU32; OUTGOING_SLOTS] =
    [AtomicU32::new(0), AtomicU32::new(0), AtomicU32::new(0)];
static OUTGOING_CURSOR: AtomicUsize = AtomicUsize::new(0);

/// 登记一条淡出流，返回最早的旧流句柄
fn push_outgoing(handle: u32) -> u32 {
    let idx = OUTGOING_CURSOR.fetch_add(1, Ordering::SeqCst) % OUTGOING_SLOTS;
    OUTGOING_STREAMS[idx].swap(handle, Ordering::SeqCst)
}

/// 从槽位中置0已经释放的淡出流
fn forget_outgoing(handle: u32) {
    for slot in OUTGOING_STREAMS.iter() {
        let _ = slot.compare_exchange(handle, 0, Ordering::SeqCst, Ordering::Relaxed);
    }
}

/// 返回并置0全部淡出流句柄
fn drain_outgoing() -> [u32; OUTGOING_SLOTS] {
    let mut taken = [0u32; OUTGOING_SLOTS];
    for (i, slot) in OUTGOING_STREAMS.iter().enumerate() {
        taken[i] = slot.swap(0, Ordering::SeqCst);
    }
    taken
}

/// 旧流音量降到 0 后的自毁回调
unsafe extern "C" fn on_old_stream_fade_out_sync(
    _handle: HSYNC,
    channel: DWORD,
    _data: DWORD,
    _user: *mut VOID,
) {
    if let Ok(api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_ref() {
            (api.chan_free)(channel);
        }
    }
    forget_outgoing(channel);
}

unsafe extern "C" fn on_slide_action_sync(
    _handle: HSYNC,
    channel: DWORD,
    _data: DWORD,
    user: *mut VOID,
) {
    // 检查并消费当前挂起的动作，如果为 ACTION_NONE，则忽略
    let action = PENDING_ACTION.swap(ACTION_NONE, Ordering::SeqCst);
    if action == ACTION_NONE {
        return;
    }
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            match action {
                ACTION_PAUSE => {
                    if WASEXCLUSIVE.load(Ordering::SeqCst) {
                        let _ = (api.wasapi_stop)(FALSE);
                    } else {
                        let _ = (api.pause)(channel);
                    }
                }
                ACTION_STOP => {
                    if WASEXCLUSIVE.load(Ordering::SeqCst) {
                        let _ = (api.wasapi_stop)(TRUE);
                    } else {
                        let _ = (api.stop)(channel);
                    }
                }
                ACTION_FREE => {
                    // 当淡出结束时自动释放旧流
                    let _ = (api.chan_free)(channel);
                }
                _ => {}
            }
        }
    }
}

/// 物理结尾兜底回调。
///
/// 播放结束的正常触发点由进度轮询负责（见 [`BassApi::report_end_event`]），
/// 这里只处理"真的放到文件尾"的情况。
unsafe extern "C" fn on_end_sync(_handle: DWORD, _channel: DWORD, _data: DWORD, user: *mut VOID) {
    let generation = user as u64;
    //根据世代号判断，只有当前流的结束事件才上报 ,这里刻意不拿锁判断是因为回调运行在 BASS 播放线程上，可能造成阻塞卡顿
    if generation != STREAM_GENERATION.load(Ordering::SeqCst) {
        return;
    }
    notify_state(USER_ENDED);
}

fn calculate_dynamic_bandwidth_linear(f_center: f32) -> f32 {
    let min_freq = *F_CENTER.first().unwrap_or(&80.0);
    let max_freq = *F_CENTER.last().unwrap_or(&16000.0);
    let min_bandwidth = 8.0;
    let max_bandwidth = 28.0;

    let clamped_f_center = f_center.clamp(min_freq, max_freq);

    // 计算归一化因子 (0.0 到 1.0)
    // 当 f_center = min_freq 时，factor = 0.0
    // 当 f_center = max_freq 时，factor = 1.0
    let factor = (clamped_f_center - min_freq) / (max_freq - min_freq);

    // 在带宽范围内进行插值
    // 从 max_bandwidth 线性地减小到 min_bandwidth
    let bandwidth = max_bandwidth + (min_bandwidth - max_bandwidth) * factor;

    bandwidth.clamp(1.0, 36.0)
}

pub struct AudioDevice {
    pub name: String,
    pub driver: String,
    pub flags: u32,
    pub id: u32,
}

impl BassApi {
    fn load() -> Result<Self, String> {
        let current_exe = env::current_exe().map_err(|e| e.to_string())?;
        let parent = current_exe
            .parent()
            .ok_or_else(|| "Cannot get parent directory of EXE".to_string())?;
        let bass_dll_dir = parent.join(BASS_DLL_DIR).join("bass.dll");
        let basswasapi_dll_dir = parent.join(BASS_DLL_DIR).join("basswasapi.dll");
        let bassfx_dll_dir = parent.join(BASS_DLL_DIR).join("bass_fx.dll");

        unsafe {
            let lib: &Library = BASS_LIB
                .get_or_try_init(|| Library::new(&bass_dll_dir).map_err(|e| e.to_string()))?;

            let wasapi_lib: &Library = WASAPI_LIB
                .get_or_try_init(|| Library::new(&basswasapi_dll_dir).map_err(|e| e.to_string()))?;

            let fx_lib: &Library = FX_LIB
                .get_or_try_init(|| Library::new(&bassfx_dll_dir).map_err(|e| e.to_string()))?;

            let init = lib.get(b"BASS_Init\0").map_err(|e| e.to_string())?;
            let get_attr = lib
                .get(b"BASS_ChannelGetAttribute\0")
                .map_err(|e| e.to_string())?;
            let set_attr = lib
                .get(b"BASS_ChannelSetAttribute\0")
                .map_err(|e| e.to_string())?;
            let slide_attr = lib
                .get(b"BASS_ChannelSlideAttribute\0")
                .map_err(|e| e.to_string())?;
            let wasapi_get_info = wasapi_lib
                .get(b"BASS_WASAPI_GetInfo\0")
                .map_err(|e| e.to_string())?;
            let stream_create = lib
                .get(b"BASS_StreamCreateFile\0")
                .map_err(|e| e.to_string())?;
            let play = lib.get(b"BASS_ChannelPlay\0").map_err(|e| e.to_string())?;
            let pause = lib.get(b"BASS_ChannelPause\0").map_err(|e| e.to_string())?;
            let stop = lib.get(b"BASS_ChannelStop\0").map_err(|e| e.to_string())?;
            let chan_get_data = lib
                .get(b"BASS_ChannelGetData\0")
                .map_err(|e| e.to_string())?;
            let chan_free = lib.get(b"BASS_ChannelFree\0").map_err(|e| e.to_string())?;
            let get_len = lib
                .get(b"BASS_ChannelGetLength\0")
                .map_err(|e| e.to_string())?;
            let get_pos = lib
                .get(b"BASS_ChannelGetPosition\0")
                .map_err(|e| e.to_string())?;
            let set_pos = lib
                .get(b"BASS_ChannelSetPosition\0")
                .map_err(|e| e.to_string())?;
            let bytes2sec = lib
                .get(b"BASS_ChannelBytes2Seconds\0")
                .map_err(|e| e.to_string())?;
            let sec2bytes = lib
                .get(b"BASS_ChannelSeconds2Bytes\0")
                .map_err(|e| e.to_string())?;
            let is_active = lib
                .get(b"BASS_ChannelIsActive\0")
                .map_err(|e| e.to_string())?;
            let stream_free = lib.get(b"BASS_StreamFree\0").map_err(|e| e.to_string())?;
            let error_get_code = lib.get(b"BASS_ErrorGetCode\0").map_err(|e| e.to_string())?;
            let free = lib.get(b"BASS_Free\0").map_err(|e| e.to_string())?;
            let wasapi_init = wasapi_lib
                .get(b"BASS_WASAPI_Init\0")
                .map_err(|e| e.to_string())?;
            let wasapi_free = wasapi_lib
                .get(b"BASS_WASAPI_Free\0")
                .map_err(|e| e.to_string())?;
            let bass_start = lib.get(b"BASS_Start\0").map_err(|e| e.to_string())?;
            let wasapi_start = wasapi_lib
                .get(b"BASS_WASAPI_Start\0")
                .map_err(|e| e.to_string())?;
            let wasapi_stop = wasapi_lib
                .get(b"BASS_WASAPI_Stop\0")
                .map_err(|e| e.to_string())?;
            let wasapi_is_started = wasapi_lib
                .get(b"BASS_WASAPI_IsStarted\0")
                .map_err(|e| e.to_string())?;
            let wasapi_get_data = wasapi_lib
                .get(b"BASS_WASAPI_GetData\0")
                .map_err(|e| e.to_string())?;
            let plugin_load = lib.get(b"BASS_PluginLoad\0").map_err(|e| e.to_string())?;
            let bass_set_sync = lib
                .get(b"BASS_ChannelSetSync\0")
                .map_err(|e| e.to_string())?;
            let fx_tempo_create = fx_lib
                .get(b"BASS_FX_TempoCreate\0")
                .map_err(|e| e.to_string())?;
            let chan_set_fx = lib.get(b"BASS_ChannelSetFX\0").map_err(|e| e.to_string())?;
            let fx_set_params = lib
                .get(b"BASS_FXSetParameters\0")
                .map_err(|e| e.to_string())?;

            let get_device_info = lib
                .get(b"BASS_GetDeviceInfo\0")
                .map_err(|e| e.to_string())?;
            let wasapi_get_device_info = wasapi_lib
                .get(b"BASS_WASAPI_GetDeviceInfo\0")
                .map_err(|e| e.to_string())?;

            let set_device = lib.get(b"BASS_SetDevice\0").map_err(|e| e.to_string())?;

            let get_device = lib.get(b"BASS_GetDevice\0").map_err(|e| e.to_string())?;

            let chan_set_device = lib
                .get(b"BASS_ChannelSetDevice\0")
                .map_err(|e| e.to_string())?;

            let set_config = lib
                .get::<BASS_SetConfig>(b"BASS_SetConfig\0")
                .map_err(|e| e.to_string())?;

            set_config(BASS_CONFIG_UNICODE, TRUE as DWORD);

            Ok(Self {
                init,
                get_attr,
                set_attr,
                slide_attr,
                wasapi_get_info,
                stream_free,
                free,
                stream_create,
                play,
                pause,
                stop,
                chan_get_data,
                chan_free,
                get_len,
                get_pos,
                set_pos,
                bytes2sec,
                sec2bytes,
                is_active,
                error_get_code,
                wasapi_init,
                wasapi_free,
                bass_start,
                wasapi_start,
                wasapi_stop,
                wasapi_is_started,
                wasapi_get_data,
                plugin_load,
                bass_set_sync,
                fx_tempo_create,
                chan_set_fx,
                fx_set_params,
                get_device_info,
                wasapi_get_device_info,
                set_device,
                get_device,
                chan_set_device,
                set_config,
                stream_handle: 0,
                path: None,
                current_driver: None,
                current_end_sec: None,
                ended_fired: false,
            })
        }
    }

    fn get_wasapi_info(&mut self) -> Result<(), String> {
        let mut info = BASS_WASAPI_INFO::default();
        unsafe {
            (self.wasapi_free)();
        };
        let result =
            unsafe { (self.wasapi_init)(-1, 0, 0, 0, WASAPI_BUFFER, 0.0, null_mut(), null_mut()) };
        self.or_err_(result)?;
        let ok = unsafe { (self.wasapi_get_info)(&mut info) };
        self.or_err_(ok)?;

        FREQ.store(info.freq, Ordering::Relaxed);
        CHANS.store(info.chans, Ordering::Relaxed);

        unsafe {
            (self.wasapi_free)();
        }
        Ok(())
    }

    fn bass_init(&mut self) -> Result<(), String> {
        unsafe {
            (self.free)();
        };
        self.get_wasapi_info()?;
        unsafe {
            (self.wasapi_free)();
        };

        let device_freq = FREQ.load(Ordering::Relaxed);

        let result =
            unsafe { (self.init)(1, device_freq, BASS_DEVICE_REINIT, null_mut(), null_mut()) };

        let current_exe = env::current_exe().map_err(|e| e.to_string())?;
        let parent = current_exe
            .parent()
            .ok_or("Cannot get parent directory of EXE".to_string())?;

        unsafe {
            for i in PLUGIN_NAME {
                let addons_path = parent.join(BASS_DLL_DIR).join(i);

                let path: Vec<u16> = OsStr::new(&addons_path)
                    .encode_wide()
                    .chain(iter::once(0))
                    .collect();

                let r = (self.plugin_load)(path.as_ptr() as *const _, BASS_UNICODE);
                self.or_err_(r as i32)?;
            }
        };

        self.or_err_(result)
    }

    fn get_volume(&self) -> Result<f32, String> {
        let mut vol: f32 = 0.0;
        let ok =
            unsafe { (self.get_attr)(self.stream_handle, BASS_ATTRIB_VOL, &mut vol as *mut _) };
        if ok == 0 {
            let err_code = unsafe { (self.error_get_code)() };
            Err(get_err_info(err_code).unwrap_or_else(|| "Unknown BASS error".to_string()))
        } else {
            let rg_scale = *REPLAYGAIN_SCALE.lock().map_err(|e| e.to_string())?;
            if rg_scale > 0.0 {
                Ok((vol / rg_scale).clamp(0.0, 1.0))
            } else {
                Ok(0.0)
            }
        }
    }

    fn apply_volume(&mut self) -> Result<(), String> {
        if self.stream_handle == 0 {
            return Ok(());
        }
        let target_vol = Self::calc_target_vol();
        let ok = unsafe { (self.set_attr)(self.stream_handle, BASS_ATTRIB_VOL, target_vol) };
        self.or_err_(ok)
    }

    fn listen_progress(&self) {
        PROGRESS_THREAD_RUNNING.store(false, Ordering::SeqCst);
        PROGRESS_THREAD_RUNNING.store(true, Ordering::SeqCst);
        thread::spawn(|| {
            while PROGRESS_THREAD_RUNNING.load(Ordering::SeqCst) {
                let speed = if let Ok(lock) = TARGET_SPEED.lock() {
                    *lock
                } else {
                    1.0
                };

                thread::sleep(Duration::from_millis((BASE_TICK / speed) as u64));

                let sink_opt = if let Ok(lock) = PROGRESS_LISTEN.lock() {
                    lock.as_ref().map(|s| s.clone())
                } else {
                    None
                };

                let mut crossfade_due = false;
                if let Some(sink) = sink_opt {
                    if let Ok(mut api_lock) = BASS_API.lock() {
                        if let Some(api) = api_lock.as_mut() {
                            if api.stream_handle != 0 {
                                let pos = api.get_pos();
                                let _ = sink.add(pos);
                                // 放在进度轮询里按位置判定是否上报结束更精确
                                crossfade_due = api.report_end_event(pos);
                            }
                        }
                    }
                }

                // 在释放 BASS_API 锁之后才广播，Dart 收到 USER_ENDED 会立刻回调
                // play_file 建新流，那里同样要拿这把锁
                if crossfade_due {
                    notify_state(USER_ENDED);
                }
            }
        });
    }

    fn set_volume(&mut self, mut vol: f32) -> Result<(), String> {
        vol = vol.clamp(0.0, 1.0);
        {
            let mut vol_lock = TARGET_VOLUME.lock().map_err(|e| e.to_string())?;
            *vol_lock = vol;
        }
        self.apply_volume()
    }

    fn calc_target_vol() -> f32 {
        let user_vol = TARGET_VOLUME.lock().map(|v| *v).unwrap_or(1.0);
        let rg_scale = REPLAYGAIN_SCALE.lock().map(|rg| *rg).unwrap_or(1.0);
        (user_vol * rg_scale).clamp(0.0, 1.0)
    }

    fn fade_in(&mut self) -> Result<(), String> {
        if self.stream_handle == 0 {
            return Ok(());
        }

        let target_vol = Self::calc_target_vol();

        if !USE_VOLUME_FADE.load(Ordering::Relaxed) {
            let ok = unsafe { (self.set_attr)(self.stream_handle, BASS_ATTRIB_VOL, target_vol) };
            return self.or_err_(ok);
        }

        let res = unsafe {
            (self.slide_attr)(
                self.stream_handle,
                BASS_ATTRIB_VOL,
                target_vol,
                VOLUME_FADE_DURATION,
            )
        };
        self.or_err_(res)
    }

    fn fade_out_and_action(&mut self, action: usize) -> Result<(), String> {
        if self.stream_handle == 0 {
            return Ok(());
        }
        // 如果未开启淡入淡出，立刻执行
        if !USE_VOLUME_FADE.load(Ordering::Relaxed) {
            return self.execute_action_immediate(action);
        }

        // 记录即将执行的动作
        PENDING_ACTION.store(action, Ordering::SeqCst);

        unsafe {
            // 注册一次性 slide 监听
            self.set_sync(
                self.stream_handle,
                BASS_SYNC_SLIDE,
                0,
                true,
                Some(on_slide_action_sync),
                action as *mut VOID,
            )?;

            // 启动音量向 0 的滑动
            let result = (self.slide_attr)(
                self.stream_handle,
                BASS_ATTRIB_VOL,
                0.0,
                VOLUME_FADE_DURATION,
            );
            self.or_err_(result)
        }
    }

    fn execute_action_immediate(&mut self, action: usize) -> Result<(), String> {
        match action {
            ACTION_PAUSE => {
                if WASEXCLUSIVE.load(Ordering::SeqCst) {
                    let res = unsafe { (self.wasapi_stop)(FALSE) };
                    self.or_err_(res)?;
                } else {
                    let res = unsafe { (self.pause)(self.stream_handle) };
                    self.or_err_(res)?;
                }
            }
            ACTION_STOP => {
                if WASEXCLUSIVE.load(Ordering::SeqCst) {
                    let res = unsafe { (self.wasapi_stop)(TRUE) };
                    self.or_err_(res)?;
                } else {
                    let res = unsafe { (self.stop)(self.stream_handle) };
                    self.or_err_(res)?;
                }
            }
            ACTION_FREE => {
                self.chan_free();
            }
            _ => {}
        }
        Ok(())
    }

    fn scan_sound_chunk(
        &mut self,
        handle: u32,
        start_bytes: u64,
        max_bytes: u64,
        threshold: f32,
        find_first: bool,
    ) -> Option<u64> {
        if unsafe { (self.set_pos)(handle, start_bytes, BASS_POS_BYTE) } == FALSE {
            return None;
        }

        let mut buffer = [0.0f32; 1024];
        let buf_bytes = (buffer.len() * size_of::<f32>()) as u32;

        let mut scanned = 0u64;
        let mut matched_pos = None;

        while scanned < max_bytes {
            let to_read = (max_bytes - scanned).min(buf_bytes as u64) as u32;
            let read =
                unsafe { (self.chan_get_data)(handle, buffer.as_mut_ptr() as *mut VOID, to_read) };
            if read == 0 || read == !0 {
                break;
            }

            let samples = (read as usize) / size_of::<f32>();
            for (i, &sample) in buffer[..samples].iter().enumerate() {
                if sample.abs() > threshold {
                    let pos = start_bytes + scanned + (i * size_of::<f32>()) as u64;
                    if find_first {
                        return Some(pos); // 头部命中立即返回
                    }
                    matched_pos = Some(pos); // 尾部持续刷新
                }
            }
            scanned += read as u64;
        }

        matched_pos
    }

    fn detect_audio_boundaries(&mut self, decode_handle: u32) -> (f64, f64) {
        let total_bytes = unsafe { (self.get_len)(decode_handle, BASS_POS_BYTE) };
        if total_bytes == 0 || total_bytes == !0 {
            return (0.0, 0.0);
        }
        let total_sec = unsafe { (self.bytes2sec)(decode_handle, total_bytes) };
        if total_sec <= 10.0 {
            return (0.0, total_sec);
        }

        let threshold_db = *SILENCE_THRESHOLD_DB
            .lock()
            .unwrap_or(Mutex::new(-50.0).lock().unwrap());
        let threshold_linear = 10.0f32.powf(threshold_db / 20.0);

        // 扫描头部，寻找第一个发声点
        let max_head_bytes =
            unsafe { (self.sec2bytes)(decode_handle, MAX_HEAD_SCAN_SECS.min(total_sec / 2.0)) };
        let start_sec =
            match self.scan_sound_chunk(decode_handle, 0, max_head_bytes, threshold_linear, true) {
                Some(pos) => unsafe { (self.bytes2sec)(decode_handle, pos) }.max(0.0),
                None => 0.0,
            };

        // 扫描尾部，寻找最后一个发声点
        let tail_sec = MAX_TAIL_SCAN_SECS.min(total_sec / 2.0);
        let tail_bytes = unsafe { (self.sec2bytes)(decode_handle, tail_sec) };
        let scan_start_bytes = total_bytes.saturating_sub(tail_bytes);

        let end_sec = match self.scan_sound_chunk(
            decode_handle,
            scan_start_bytes,
            tail_bytes,
            threshold_linear,
            false,
        ) {
            Some(pos) => unsafe { (self.bytes2sec)(decode_handle, pos) }.min(total_sec),
            // 整个尾部窗口都没声音，则回退到窗口起点
            None => unsafe { (self.bytes2sec)(decode_handle, scan_start_bytes) }.max(start_sec),
        };

        (start_sec, end_sec)
    }

    /// 用一条临时解码流探测首尾静音边界。
    ///
    /// 不影响播放流，且探测更准确
    fn scan_boundaries(&mut self, wide: &[u16]) -> (f64, f64) {
        let scan_handle = unsafe {
            (self.stream_create)(
                BASS_FILE_NAME,
                wide.as_ptr() as *const VOID,
                0,
                0,
                BASS_UNICODE | BASS_STREAM_DECODE | BASS_SAMPLE_FLOAT,
            )
        };
        if scan_handle == 0 || scan_handle == u32::MAX {
            return (0.0, 0.0);
        }

        let boundaries = self.detect_audio_boundaries(scan_handle);
        unsafe {
            (self.stream_free)(scan_handle);
        }
        boundaries
    }

    /// 判断是否该上报结束音频结束事件，[`USE_CROSSFADE`] 和 [`SKIP_SILENCE`]的值会影响其上报的时间
    fn report_end_event(&mut self, pos: f64) -> bool {
        if self.ended_fired {
            return false;
        }
        // 只在真正出声时推进过渡
        if CURRENT_STATE.load(Ordering::SeqCst) != USER_PLAYING {
            return false;
        }
        let Some(end_sec) = self.current_end_sec else {
            return false;
        };

        // 过渡时长倍速换算
        // 开了交叉过渡且不是独占模式才计算过渡延迟
        let cf_sec =
            if USE_CROSSFADE.load(Ordering::Relaxed) && !WASEXCLUSIVE.load(Ordering::Relaxed) {
                (CROSSFADE_DURATION.load(Ordering::Relaxed) as f64) / 1000.0
            } else {
                0.0
            };
        let speed = TARGET_SPEED.lock().map(|s| *s as f64).unwrap_or(1.0);
        let trigger_sec = end_sec - cf_sec * speed;

        if trigger_sec <= 0.0 || pos < trigger_sec {
            return false;
        }
        self.ended_fired = true;
        true
    }

    fn set_sync(
        &mut self,
        handle: u32,
        sync_type: u32,
        param: u64,
        once: bool,
        call_back: SYNCPROC,
        user: *mut VOID,
    ) -> Result<(), String> {
        let flag = if once {
            sync_type | BASS_SYNC_ONETIME
        } else {
            sync_type
        };

        unsafe {
            let sync_handle = (self.bass_set_sync)(handle, flag, param, call_back, user);
            self.or_err_(sync_handle as i32)
        }
    }

    fn setup_stream(&mut self, path: String) -> Result<u32, String> {
        if !WASEXCLUSIVE.load(Ordering::SeqCst) {
            if let Some(device) = self
                .current_driver
                .as_deref()
                .and_then(|d| self.find_current_device(d))
            {
                // 防止用户之前在独占模式下选过该设备，切回普通模式时该设备尚未 BASS_Init
                self.ensure_bass_device_ready(&device)?;

                let res = unsafe { (self.set_device)(device.id) };
                self.or_err_(res)?;
            }
        }

        let wide: Vec<u16> = OsStr::new(&path)
            .encode_wide()
            .chain(iter::once(0))
            .collect();

        // 用一条临时流探测静音边界，再建播放流，播放流全程不被影响
        let (start_sec, end_sec) =
            if SKIP_SILENCE.load(Ordering::Relaxed) || USE_CROSSFADE.load(Ordering::Relaxed) {
                self.scan_boundaries(&wide)
            } else {
                (0.0, 0.0)
            };

        // 创建解码源流
        let handle = unsafe {
            (self.stream_create)(
                BASS_FILE_NAME,
                wide.as_ptr() as *const VOID,
                0,
                0,
                BASS_UNICODE | BASS_ASYNCFILE | BASS_STREAM_DECODE | BASS_SAMPLE_FLOAT,
            )
        };
        self.or_err_(handle as i32)?;

        // 创建 Tempo 变调/变速流
        let fx_flag = if WASEXCLUSIVE.load(Ordering::SeqCst) {
            BASS_FX_FREESOURCE | BASS_STREAM_DECODE
        } else {
            BASS_FX_FREESOURCE
        };
        let fx_handle = unsafe { (self.fx_tempo_create)(handle, fx_flag) };
        if fx_handle == 0 || fx_handle == u32::MAX {
            let err_code = unsafe { (self.error_get_code)() };
            unsafe { (self.stream_free)(handle) };
            return Err(get_err_info(err_code)
                .unwrap_or_else(|| format!("Unknown BASS error | ERR_CODE<{}>", err_code)));
        }

        // 定位初始播放位置
        let mut initial_pos = 0.0;
        if start_sec > 0.02 {
            let start_bytes = unsafe { (self.sec2bytes)(fx_handle, start_sec) };
            if start_bytes != !0
                && unsafe { (self.set_pos)(fx_handle, start_bytes, BASS_POS_BYTE) } != FALSE
            {
                initial_pos = start_sec;
            }
        }

        // 立即向 Flutter 广播初始进度，杜绝 Slider 越界
        if let Ok(lock) = PROGRESS_LISTEN.lock() {
            if let Some(sink) = lock.as_ref() {
                let _ = sink.add(initial_pos);
            }
        }

        // 记录末尾静音点，交叉过渡的触发点由进度轮询按当前倍速现算
        let cf_enabled =
            USE_CROSSFADE.load(Ordering::Relaxed) || SKIP_SILENCE.load(Ordering::Relaxed);
        self.current_end_sec = if cf_enabled && end_sec > initial_pos {
            Some(end_sec)
        } else {
            None
        };
        self.ended_fired = false;

        // 兜底物理结尾监听。世代号随 user 指针带入回调，用于丢弃陈旧流的结束事件
        let generation = STREAM_GENERATION.fetch_add(1, Ordering::SeqCst) + 1;
        self.set_sync(
            fx_handle,
            BASS_SYNC_END,
            0,
            true,
            Some(on_end_sync),
            generation as *mut VOID,
        )?;

        // 将控制句柄正式切换到新流并初始化 EQ
        self.stream_handle = fx_handle;
        self.path = Some(path);
        self.set_all_eq_params();
        Ok(fx_handle)
    }
    fn create_stream(&mut self, path: String) -> Result<(), String> {
        self.stop()?;
        self.chan_free();
        self.setup_stream(path)?;
        Ok(())
    }

    /// 交叉渐变切歌
    fn play_file_crossfade(&mut self, path: String) -> Result<(), String> {
        let old_handle = self.stream_handle;
        let cf_ms = CROSSFADE_DURATION.load(Ordering::Relaxed);

        // 构建新流，旧流此时仍在播放并正常发声
        let new_handle = self.setup_stream(path)?;

        // 登记旧流并拿出最早的流销毁
        let evicted = push_outgoing(old_handle);
        if evicted != 0 {
            unsafe {
                (self.chan_free)(evicted);
            }
        }

        // 这里是为了清除旧流仍可能进行的滑动，时间设为0使其马上跑自毁回调，释放旧流
        let mut old_vol: f32 = 0.0;
        unsafe {
            (self.get_attr)(old_handle, BASS_ATTRIB_VOL, &mut old_vol as *mut _);
            (self.slide_attr)(old_handle, BASS_ATTRIB_VOL, old_vol, 0);
        }

        // 旧流平滑淡出，结束时同步方法自动释放流
        self.set_sync(
            old_handle,
            BASS_SYNC_SLIDE,
            0,
            true,
            Some(on_old_stream_fade_out_sync),
            null_mut(),
        )?;
        unsafe {
            (self.slide_attr)(old_handle, BASS_ATTRIB_VOL, 0.0, cf_ms);
        }

        // 新流从音量 0 开始起播并向目标音量淡入
        let target_vol = Self::calc_target_vol();
        unsafe {
            (self.set_attr)(new_handle, BASS_ATTRIB_VOL, 0.0);
            (self.bass_start)();
            (self.play)(new_handle, FALSE);
            (self.slide_attr)(new_handle, BASS_ATTRIB_VOL, target_vol, cf_ms);
        }

        notify_state(USER_PLAYING);
        Ok(())
    }

    fn play_file(&mut self, path: String) -> Result<(), String> {
        let current_state = CURRENT_STATE.load(Ordering::SeqCst);
        let is_crossfade_eligible = USE_CROSSFADE.load(Ordering::Relaxed)
            && !WASEXCLUSIVE.load(Ordering::SeqCst)
            && self.stream_handle != 0
            && (current_state == USER_PLAYING || current_state == USER_ENDED); //歌曲自然放完自动切歌(USER_ENDED)

        if is_crossfade_eligible {
            self.play_file_crossfade(path)
        } else {
            self.create_stream(path.clone())?;
            self.path = Some(path);
            self.apply_volume()?;
            self.resume()
        }
    }

    fn set_all_eq_params(&mut self) {
        unsafe {
            if self.stream_handle == 0 {
                return;
            }
            let mut eq_params = BASS_DX8_PARAMEQ::default();
            for (index, center_fre) in F_CENTER.into_iter().enumerate() {
                let eq = (self.chan_set_fx)(self.stream_handle, BASS_FX_DX8_PARAMEQ, 0);
                if eq == 0 {
                    let err_code = (self.error_get_code)();
                    println!(
                        "{}",
                        get_err_info(err_code).unwrap_or_else(|| format!(
                            "Unknown BASS error | ERR_CODE<{}>",
                            err_code
                        ))
                    );
                    return;
                }
                eq_params.fCenter = center_fre;
                eq_params.fBandwidth = calculate_dynamic_bandwidth_linear(center_fre);

                let gain = if let Ok(lock) = TARGET_FGAINS.lock() {
                    lock[index]
                } else {
                    0.0
                };
                eq_params.fGain = gain;

                let params_ptr = &eq_params as *const BASS_DX8_PARAMEQ as *const VOID;
                let ok = (self.fx_set_params)(eq, params_ptr);
                if ok == 0 {
                    let err_code = (self.error_get_code)();
                    println!(
                        "{}",
                        get_err_info(err_code).unwrap_or_else(|| format!(
                            "Unknown BASS error | ERR_CODE<{}>",
                            err_code
                        ))
                    );
                    continue;
                }
                if let Ok(mut handles) = EQ_HANDLES.lock() {
                    handles[index] = eq;
                } else {
                    println!("Failed to acquire lock on EQ_HANDLES.");
                }
            }
        };
    }

    fn set_eq_params(&mut self, fre_center_index: i32, gain: f32) {
        let gain = gain.clamp(-12.0, 12.0);
        let fre_center_index = fre_center_index as usize;
        if let Ok(mut gains) = TARGET_FGAINS.lock() {
            gains[fre_center_index] = gain;
        } else {
            eprintln!("Failed to acquire lock on TARGET_FGAINS.");
        }
        unsafe {
            if self.stream_handle == 0 || !(0..F_CENTER.len()).contains(&fre_center_index) {
                return;
            }
            let eq_params = BASS_DX8_PARAMEQ {
                fCenter: F_CENTER[fre_center_index],
                fBandwidth: calculate_dynamic_bandwidth_linear(F_CENTER[fre_center_index]),
                fGain: gain,
            };
            let params_ptr = &eq_params as *const BASS_DX8_PARAMEQ as *const VOID;

            let handle = if let Ok(lock) = EQ_HANDLES.lock() {
                lock[fre_center_index]
            } else {
                0
            };

            let ok = (self.fx_set_params)(handle, params_ptr);
            if ok == 0 {
                let err_code = (self.error_get_code)();
                println!(
                    "{}",
                    get_err_info(err_code)
                        .unwrap_or_else(|| format!("Unknown BASS error | ERR_CODE<{}>", err_code))
                );
            }
        }
    }

    fn resume(&mut self) -> Result<(), String> {
        // 一旦恢复播放，立即作废任何挂起的动作
        PENDING_ACTION.store(ACTION_NONE, Ordering::SeqCst);
        if WASEXCLUSIVE.load(Ordering::SeqCst) {
            self.apply_wasapi_init()?;
            let active = unsafe { (self.wasapi_is_started)() };
            if active != TRUE {
                let result = unsafe { (self.wasapi_start)() };
                self.or_err_(result)?;
            }
        } else {
            let result = unsafe { (self.bass_start)() };
            self.or_err_(result)?;
            let result = unsafe { (self.play)(self.stream_handle, FALSE) };
            self.or_err_(result)?;
        }
        self.fade_in()?;
        notify_state(USER_PLAYING);
        Ok(())
    }

    fn pause(&mut self) -> Result<(), String> {
        notify_state(USER_PAUSED);
        self.fade_out_and_action(ACTION_PAUSE)
    }

    fn stop(&mut self) -> Result<(), String> {
        notify_state(USER_STOPPED);
        self.fade_out_and_action(ACTION_STOP)
    }

    fn chan_get_data(&mut self) -> Option<Vec<f32>> {
        if self.stream_handle == 0 {
            return None;
        }
        let data_size = 256; // 512点FFT返回 256个值
        let mut buffer = vec![0.0f32; data_size];
        let buffer_ptr = buffer.as_mut_ptr() as *mut VOID;
        unsafe {
            let ok = if WASEXCLUSIVE.load(Ordering::SeqCst) {
                // 独占模式下，从 WASAPI 获取数据
                (self.wasapi_get_data)(buffer_ptr, BASS_DATA_FFT512)
            } else {
                // 普通模式下，从频道获取数据
                (self.chan_get_data)(self.stream_handle, buffer_ptr, BASS_DATA_FFT512)
            };

            if ok == !0 {
                // 失败返回 -1 (!0)
                let err_code = (self.error_get_code)();
                println!(
                    "{}",
                    get_err_info(err_code)
                        .unwrap_or_else(|| format!("Unknown BASS error | ERR_CODE<{}>", err_code))
                );
                return None;
            }
        };

        if buffer.len() != data_size {
            buffer.resize(data_size, 0.0f32);
        }

        // 对数缩放
        let log_gain_multiplier = 1000.0; // 调高这个值可以更早地看到低幅度变化
        let log_offset = 1.0; // 避免 log(0)，并提供一个基础值

        for v in &mut buffer {
            let transformed_val = (v.abs() * log_gain_multiplier + log_offset).log10();
            *v = transformed_val;
        }

        let min_val = buffer.iter().copied().reduce(f32::min).unwrap_or(0.0);
        let max_val = buffer.iter().copied().reduce(f32::max).unwrap_or(1.0);
        let range = max_val - min_val;

        for v in &mut buffer {
            let percentage = if range > 0.0f32 {
                ((*v - min_val) / range).clamp(0.0, 1.0)
            } else {
                0.0
            };
            *v = percentage;
        }

        Some(buffer)
    }

    fn toggle(&mut self) -> Result<(), String> {
        match CURRENT_STATE.load(Ordering::SeqCst) {
            USER_PLAYING => self.pause(),
            USER_PAUSED | USER_STOPPED => self.resume(),
            _ => Ok(()),
        }
    }

    fn get_len(&mut self) -> f64 {
        if self.stream_handle == 0 {
            return 0.0;
        }

        let len_bytes = unsafe { (self.get_len)(self.stream_handle, BASS_POS_BYTE) };
        let err_code = unsafe { (self.error_get_code)() };
        if err_code != 0 {
            if err_code == BASS_ERROR_HANDLE {
                self.chan_free();
            }
            println!("BASS failed, error code: {}", err_code);
            0.0
        } else {
            unsafe { (self.bytes2sec)(self.stream_handle, len_bytes) }
        }
    }

    fn get_pos(&mut self) -> f64 {
        if self.stream_handle == 0 {
            return 0.0;
        }

        let pos_bytes = unsafe { (self.get_pos)(self.stream_handle, BASS_POS_BYTE) };
        if pos_bytes == !0 {
            let err_code = unsafe { (self.error_get_code)() };
            if err_code == BASS_ERROR_HANDLE {
                self.chan_free();
            }
            println!("BASS failed, error code: {}", err_code);
            0.0
        } else {
            let mut final_bytes = pos_bytes;
            if WASEXCLUSIVE.load(Ordering::Relaxed) {
                let buffered_bytes =
                    unsafe { (self.wasapi_get_data)(null_mut(), BASS_DATA_AVAILABLE) }; // 获取缓冲区大小
                if buffered_bytes > 0 && buffered_bytes != !0 {
                    final_bytes = final_bytes.saturating_sub(buffered_bytes as u64);
                    // 真实进度 = 解码进度 - 缓冲区残留
                }
            }
            unsafe { (self.bytes2sec)(self.stream_handle, final_bytes) }.max(0.0)
        }
    }

    fn set_pos(&mut self, pos: f64) -> Result<(), String> {
        if self.stream_handle == 0 {
            return Ok(());
        }
        // seek了则马上取消淡出流
        for outgoing in drain_outgoing() {
            if outgoing != 0 {
                unsafe {
                    (self.chan_free)(outgoing);
                }
            }
        }

        let bytes = unsafe { (self.sec2bytes)(self.stream_handle, pos) };
        let ok = unsafe { (self.set_pos)(self.stream_handle, bytes, BASS_POS_BYTE) };
        // seek 后重新判定结束点，往回跳要能再次触发，往前跳过触发点则直接切换
        self.ended_fired = false;
        self.apply_volume()?;
        self.or_err_(ok)
    }

    fn set_speed(&mut self, mut speed: f32) {
        speed = speed.clamp(0.5, 2.0);
        if let Ok(mut lock) = TARGET_SPEED.lock() {
            *lock = speed;
        }
        let ok = unsafe {
            if self.stream_handle == 0 {
                if let Ok(mut lock) = TARGET_SPEED.lock() {
                    *lock = 1.0;
                }
                return;
            }
            (self.set_attr)(self.stream_handle, BASS_ATTRIB_TEMPO, (speed - 1.0) * 100.0)
        };
        if ok == 0 {
            if let Ok(mut lock) = TARGET_SPEED.lock() {
                *lock = 1.0;
            }
            let err_code = unsafe { (self.error_get_code)() };
            println!(
                "{}",
                get_err_info(err_code)
                    .unwrap_or_else(|| format!("Unknown BASS error | ERR_CODE<{}>", err_code))
            );
        }
    }

    // fn get_state(&self) -> Option<u32> {
    //     if self.stream_handle == 0 {
    //         None
    //     } else if WASEXCLUSIVE.load(Ordering::SeqCst) {
    //         let active = unsafe { (self.wasapi_is_started)() };
    //         if active == TRUE {
    //             Some(BASS_ACTIVE_PLAYING)
    //         } else {
    //             Some(BASS_ACTIVE_PAUSED)
    //         }
    //     } else {
    //         Some(unsafe { (self.is_active)(self.stream_handle) })
    //     }
    // }

    // fn stream_free(&mut self) {
    //     if self.stream_handle != 0 {
    //         unsafe { (self.stream_free)(self.stream_handle) };
    //         self.stream_handle = 0;
    //     }
    // }

    fn chan_free(&mut self) {
        if self.stream_handle != 0 {
            unsafe {
                (self.chan_free)(self.stream_handle);
                (self.wasapi_free)();
            };
            self.stream_handle = 0;
        }

        // 清理可能遗留的淡出流
        for outgoing in drain_outgoing() {
            if outgoing != 0 {
                unsafe {
                    (self.chan_free)(outgoing);
                }
            }
        }

        self.current_end_sec = None;
        self.ended_fired = false;

        notify_state(USER_STOPPED);
    }

    fn or_err_(&mut self, result: i32) -> Result<(), String> {
        if result == FALSE || result == -1 {
            let err_code = unsafe { (self.error_get_code)() };
            if err_code == 0 {
                Ok(())
            } else {
                if err_code == BASS_ERROR_HANDLE {
                    self.chan_free();
                }

                let err_str = get_err_info(err_code)
                    .unwrap_or_else(|| format!("Unknown BASS error | ERR_CODE<{}>", err_code));
                println!("{}", err_str);
                Err(err_str)
            }
        } else {
            Ok(())
        }
    }

    fn switch_exclusive_mode(&mut self, exclusive: bool) -> Result<(), String> {
        unsafe {
            (self.wasapi_free)();
        }
        let last_pos = self.get_pos();
        WASEXCLUSIVE.store(exclusive, Ordering::SeqCst);
        let path = self.path.clone();

        if self.stream_handle != 0 && path.is_some() {
            self.create_stream(path.unwrap_or("".to_string()))?;
            self.set_pos(last_pos)?;
            thread::sleep(Duration::from_millis(50)); // 等待流被完全释放
            self.resume()?
        }
        Ok(())
    }

    fn apply_wasapi_init(&mut self) -> Result<(), String> {
        unsafe {
            (self.wasapi_free)();
        }
        let flags = if WASEXCLUSIVE.load(Ordering::SeqCst) {
            BASS_WASAPI_EXCLUSIVE | BASS_WASAPI_AUTOFORMAT | BASS_WASAPI_EVENT | BASS_WASAPI_BUFFER
        } else {
            0
        };

        let device = self
            .current_driver
            .as_deref()
            .and_then(|d| self.find_current_device(d))
            .map(|dev| dev.id as i32)
            .unwrap_or(-1);

        let mut result = 0;
        for _ in 0..5 {
            // 重试五次
            result = unsafe {
                (self.wasapi_init)(
                    device,
                    0,
                    0,
                    flags,
                    WASAPI_BUFFER,
                    0.0,
                    WASAPIPROC_BASS,
                    self.stream_handle as *mut VOID,
                )
            };
            if result > 0 {
                return Ok(());
            }

            let err_code = unsafe { (self.error_get_code)() };
            if err_code != BASS_ERROR_BUSY {
                break;
            }

            thread::sleep(Duration::from_millis(50)); // 等待流被完全释放
        }
        self.or_err_(result)
    }

    fn get_devices(&self) -> Vec<AudioDevice> {
        let mut devices = Vec::new();

        if WASEXCLUSIVE.load(Ordering::Relaxed) {
            let mut count: DWORD = 0;
            loop {
                let mut w_info = BASS_WASAPI_DEVICEINFO {
                    name: null(),
                    id: null(),
                    type_: 0,
                    flags: 0,
                    minperiod: 0.0,
                    defperiod: 0.0,
                    mixfreq: 0,
                    mixchans: 0,
                };
                if unsafe { (self.wasapi_get_device_info)(count, &mut w_info) } == FALSE {
                    break;
                }
                let is_enabled = (w_info.flags & BASS_DEVICE_ENABLED) != 0;
                let is_output = (w_info.flags & BASS_DEVICE_INPUT) == 0
                    && (w_info.flags & BASS_DEVICE_LOOPBACK) == 0;

                if is_enabled && is_output {
                    devices.push(AudioDevice {
                        name: Self::ptr_to_string(w_info.name),
                        driver: Self::ptr_to_string(w_info.id),
                        flags: w_info.flags,
                        id: count,
                    });
                }
                count += 1;
            }
        } else {
            let mut count: DWORD = 1; // 设备 0 永远是 "No sound" 设备
            loop {
                let mut info = BASS_DEVICEINFO {
                    name: null(),
                    driver: null(),
                    flags: 0,
                };
                if unsafe { (self.get_device_info)(count, &mut info) } == FALSE {
                    break;
                }
                if (info.flags & BASS_DEVICE_ENABLED) != 0 {
                    devices.push(AudioDevice {
                        name: Self::ptr_to_string(info.name),
                        driver: Self::ptr_to_string(info.driver),
                        flags: info.flags,
                        id: count,
                    });
                }
                count += 1;
            }
        }

        devices
    }

    fn set_device(&mut self, driver: String) -> Result<(), String> {
        let current_device = self
            .find_current_device(&driver)
            .ok_or_else(|| "Error getting device info".to_string())?;

        self.current_driver = Some(driver);

        if WASEXCLUSIVE.load(Ordering::Relaxed) {
            let was_playing = CURRENT_STATE.load(Ordering::SeqCst) == USER_PLAYING;
            unsafe {
                (self.wasapi_free)();
            }
            if self.stream_handle != 0 {
                self.apply_wasapi_init()?;
                if was_playing {
                    let res = unsafe { (self.wasapi_start)() };
                    self.or_err_(res)?;
                }
            }
        } else {
            self.ensure_bass_device_ready(&current_device)?;

            let res = unsafe { (self.set_device)(current_device.id) };
            self.or_err_(res)?;

            for slot in OUTGOING_STREAMS.iter() {
                let outgoing = slot.load(Ordering::SeqCst);
                if outgoing != 0 {
                    let moved = unsafe { (self.chan_set_device)(outgoing, current_device.id) };
                    if moved == FALSE
                        && slot
                            .compare_exchange(outgoing, 0, Ordering::SeqCst, Ordering::Relaxed)
                            .is_ok()
                    {
                        unsafe {
                            (self.chan_free)(outgoing);
                        }
                    }
                }
            }

            if self.stream_handle != 0 {
                let moved =
                    unsafe { (self.chan_set_device)(self.stream_handle, current_device.id) };
                if moved == FALSE {
                    let last_pos = self.get_pos();
                    let was_playing = CURRENT_STATE.load(Ordering::SeqCst) == USER_PLAYING;
                    if let Some(path) = self.path.clone() {
                        self.create_stream(path)?;
                        self.set_pos(last_pos)?;
                        self.apply_volume()?;
                        if was_playing {
                            self.resume()?;
                        }
                    }
                }
            }
        }
        Ok(())
    }

    fn find_current_device(&self, driver: &str) -> Option<AudioDevice> {
        self.get_devices().into_iter().find(|d| d.driver == driver)
    }

    fn get_devices_and_current(&self) -> (Vec<AudioDevice>, Option<String>) {
        (self.get_devices(), self.current_driver.clone())
    }

    fn ensure_bass_device_ready(&mut self, dev: &AudioDevice) -> Result<(), String> {
        if (dev.flags & BASS_DEVICE_INIT) == 0 {
            let device_freq = FREQ.load(Ordering::Relaxed);
            let res = unsafe {
                (self.init)(
                    dev.id as INT,
                    device_freq,
                    BASS_DEVICE_REINIT,
                    null_mut(),
                    null_mut(),
                )
            };
            self.or_err_(res)?;
        }
        let res = unsafe { (self.set_device)(dev.id) };
        self.or_err_(res)
    }

    fn ptr_to_string(ptr: *const CHAR) -> String {
        if ptr.is_null() {
            String::from("Unknown device")
        } else {
            unsafe { CStr::from_ptr(ptr) }
                .to_string_lossy()
                .into_owned()
        }
    }
}

impl Drop for BassApi {
    fn drop(&mut self) {
        unsafe {
            (self.free)();
            (self.wasapi_free)();
            PROGRESS_THREAD_RUNNING.store(false, Ordering::SeqCst);
            notify_state(USER_STOPPED);
        }
    }
}

#[flutter_rust_bridge::frb]
pub fn load_lib() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    *api_lock = Some(BassApi::load()?);
    Ok(())
}

#[flutter_rust_bridge::frb]
pub fn init_bass() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.bass_init()
}

#[flutter_rust_bridge::frb]
pub fn audio_event_stream(sink: StreamSink<u32>) {
    if let Ok(mut lock) = AUDIO_EVENT.lock() {
        *lock = Some(sink);
    }
}

#[flutter_rust_bridge::frb]
pub fn progress_listen(sink: StreamSink<f64>) {
    if let Ok(mut lock) = PROGRESS_LISTEN.lock() {
        *lock = Some(sink);
    }
    if let Ok(api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_ref() {
            api.listen_progress();
        }
    }
}

#[flutter_rust_bridge::frb]
pub fn switch_exclusive_mode(exclusive: bool) -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.switch_exclusive_mode(exclusive)
}

#[flutter_rust_bridge::frb]
pub fn play_file(path: String) -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.play_file(path)
}

#[flutter_rust_bridge::frb]
pub fn resume() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.resume()
}

#[flutter_rust_bridge::frb]
pub fn pause() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.pause()
}

#[flutter_rust_bridge::frb]
pub fn stop() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.stop()
}

#[flutter_rust_bridge::frb]
pub fn get_len() -> f64 {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            return api.get_len();
        }
    }
    0.0
}

#[flutter_rust_bridge::frb]
pub fn get_position() -> f64 {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            return api.get_pos();
        }
    }
    0.0
}

#[flutter_rust_bridge::frb]
pub fn set_position(pos: f64) -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.set_pos(pos)
}

#[flutter_rust_bridge::frb]
pub fn toggle() -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.toggle()
}

#[flutter_rust_bridge::frb]
pub fn get_volume() -> Result<f32, String> {
    let api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_ref()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.get_volume()
}

#[flutter_rust_bridge::frb]
pub fn set_volume(vol: f32) -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.set_volume(vol)
}

#[flutter_rust_bridge::frb]
pub fn set_replay_gain(gain_db: f32, peak: f32) {
    let scale = 10.0f32.powf(gain_db / 20.0);
    let scale = scale.min(0.98 / peak);
    if let Ok(mut lock) = REPLAYGAIN_SCALE.lock() {
        *lock = scale;
    }
}

#[flutter_rust_bridge::frb]
pub fn set_speed(speed: f32) {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            api.set_speed(speed);
        }
    }
}

#[flutter_rust_bridge::frb]
pub fn set_eq_params(fre_center_index: i32, gain: f32) {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            api.set_eq_params(fre_center_index, gain);
        }
    }
}

#[flutter_rust_bridge::frb]
pub fn get_chan_data() -> Option<Vec<f32>> {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            return api.chan_get_data();
        }
    }
    None
}

#[flutter_rust_bridge::frb]
pub fn set_use_volume_fade(value: bool) {
    USE_VOLUME_FADE.store(value, Ordering::Relaxed);
}

#[flutter_rust_bridge::frb]
pub fn set_use_crossfade(value: bool) {
    USE_CROSSFADE.store(value, Ordering::Relaxed);
}

#[flutter_rust_bridge::frb]
pub fn set_crossfade_duration(duration_ms: u32) {
    CROSSFADE_DURATION.store(duration_ms, Ordering::Relaxed);
}

#[flutter_rust_bridge::frb]
pub fn set_skip_silence(enabled: bool) {
    SKIP_SILENCE.store(enabled, Ordering::Relaxed);
}

#[flutter_rust_bridge::frb]
pub fn set_silence_threshold(threshold_db: f32) {
    if let Ok(mut lock) = SILENCE_THRESHOLD_DB.lock() {
        *lock = threshold_db;
    }
}

#[flutter_rust_bridge::frb]
pub fn get_devices_and_current() -> Option<(Vec<AudioDevice>, Option<String>)> {
    if let Ok(mut api_lock) = BASS_API.lock() {
        if let Some(api) = api_lock.as_mut() {
            return Some(api.get_devices_and_current());
        }
    }
    None
}

#[flutter_rust_bridge::frb]
pub fn set_device(driver: String) -> Result<(), String> {
    let mut api_lock = BASS_API.lock().map_err(|e| format!("Lock error: {}", e))?;
    let api = api_lock
        .as_mut()
        .ok_or_else(|| "BASS_API is None".to_string())?;
    api.set_device(driver)
}
