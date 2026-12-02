use core::ffi::{c_char, c_double, c_float, c_int, c_uint, c_void};
use std::ffi::c_ulonglong;

pub(crate) type BOOL = c_int;
pub(crate) type INT = c_int;
pub(crate) type DWORD = c_uint;
pub(crate) type QWORD = c_ulonglong;
pub(crate) type FLOAT = c_float;
pub(crate) type DOUBLE = c_double;
pub(crate) type CHAR = c_char;
pub(crate) type VOID = c_void;

pub(crate) type HWND = *mut VOID;
pub(crate) type HSTREAM = DWORD;
pub(crate) type HSYNC = DWORD;
pub(crate) type HFX = DWORD;
pub(crate) type HPLUGIN = DWORD;

pub const TRUE: i32 = 1;
pub const FALSE: i32 = 0;