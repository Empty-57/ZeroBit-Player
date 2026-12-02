use crate::api::bass::bass_type::{DWORD, HSTREAM};

pub(crate) type BASS_FX_TempoCreate = unsafe extern "C" fn(chan: DWORD, flags: DWORD) -> HSTREAM;

pub const BASS_FX_FREESOURCE: u32 = 0x10000;

pub const BASS_ATTRIB_TEMPO: u32 = 0x10000;
