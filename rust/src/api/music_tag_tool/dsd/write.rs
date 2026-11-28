use super::{dff_chunks, fourcc, id3_bytes, invalid, probe, Container};
use anyhow::{ensure, Context, Result};
use byteorder::{BigEndian, LittleEndian, ReadBytesExt, WriteBytesExt};
use id3::Tag;
use std::fs::{self, File};
use std::io::{self, Cursor, Read, Seek, SeekFrom, Write};
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::sync::{
    atomic::{AtomicU64, Ordering},
    Mutex,
};
use windows::core::{HSTRING, PCWSTR};
use windows::Win32::Storage::FileSystem::{ReplaceFileW, REPLACE_FILE_FLAGS};

static EDIT_LOCK: Mutex<()> = Mutex::new(());
static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);

struct TempPath(PathBuf);

impl TempPath {
    fn create(target: &Path) -> io::Result<(Self, File)> {
        loop {
            let seq = NEXT_TEMP.fetch_add(1, Ordering::Relaxed);
            let path = target.with_file_name(format!(".zerobit-{}-{seq}.tmp", std::process::id()));
            match File::create_new(&path) {
                Ok(file) => return Ok((Self(path), file)),
                Err(err) if err.kind() == io::ErrorKind::AlreadyExists => continue,
                Err(err) => return Err(err),
            }
        }
    }
}

impl Drop for TempPath {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

pub(in super::super) fn edit(path: &Path, update: impl FnOnce(&mut Tag)) -> Result<bool> {
    if probe(&mut File::open(path)?)?.is_none() {
        return Ok(false);
    }
    // 获取锁后重新打开，连续或并发的编辑都以上一次提交的文件为基础。
    let _guard = EDIT_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let path = path.canonicalize()?;
    let mut source = File::open(&path)?;
    let container = probe(&mut source)?.context("待保存文件的格式已改变")?;
    let (temp, mut output) = TempPath::create(&path)?;
    match container {
        Container::Dsf => write_dsf(&mut source, &mut output, update)?,
        Container::Dff(size) => write_dff(&mut source, &mut output, size, update)?,
    }
    output.sync_all()?;
    drop(output);
    drop(source);
    // 同目录替换保留目标文件的访问控制和其他命名数据流。
    unsafe {
        ReplaceFileW(
            &HSTRING::from(path.as_os_str()),
            &HSTRING::from(temp.0.as_os_str()),
            PCWSTR::null(),
            REPLACE_FILE_FLAGS(0),
            None,
            None,
        )
    }
    .context("替换音频文件失败")?;
    Ok(true)
}

fn copy_range(source: &mut File, output: &mut File, range: Range<u64>) -> io::Result<()> {
    let len = range
        .end
        .checked_sub(range.start)
        .ok_or_else(|| invalid("复制范围无效"))?;
    source.seek(SeekFrom::Start(range.start))?;
    if io::copy(&mut source.take(len), output)? != len {
        return Err(invalid("复制时音频文件被截断"));
    }
    Ok(())
}

fn load_tag(source: &mut File, range: Range<u64>) -> Result<(Tag, u64)> {
    let (bytes, end) = id3_bytes(source, range)?;
    // 读取展示可以使用部分标签，写回必须先成功解析原标签。
    Ok((
        Tag::read_from2(Cursor::new(bytes)).context("原 ID3 标签解析失败")?,
        end,
    ))
}

fn encode(mut tag: Tag, update: impl FnOnce(&mut Tag)) -> Result<Vec<u8>> {
    update(&mut tag);
    let mut bytes = Vec::new();
    tag.write_to(&mut bytes, tag.version())
        .context("编码 ID3 标签失败")?;
    ensure!(bytes.len() - 10 <= 0x0fff_ffff, "标签超过 ID3v2 的大小限制");
    Ok(bytes)
}

fn write_dsf(source: &mut File, output: &mut File, update: impl FnOnce(&mut Tag)) -> Result<()> {
    let header = source.read_u64::<LittleEndian>()?;
    let file_end = source.metadata()?.len();
    source.seek_relative(8)?;
    let pointer = source.read_u64::<LittleEndian>()?;
    ensure!(
        header >= 28 && file_end.saturating_sub(header) >= 52,
        "DSF 文件头无效"
    );
    source.seek(SeekFrom::Start(header))?;
    ensure!(&fourcc(source)? == b"fmt ", "DSF 缺少格式块");
    let fmt_size = source.read_u64::<LittleEndian>()?;
    ensure!(
        (52..=file_end - header).contains(&fmt_size),
        "DSF 格式块长度无效"
    );
    let data = header + fmt_size;
    source.seek(SeekFrom::Start(data))?;
    ensure!(&fourcc(source)? == b"data", "DSF 缺少音频数据块");
    let data_size = source.read_u64::<LittleEndian>()?;
    ensure!(
        (12..=file_end - data).contains(&data_size),
        "DSF 音频块长度无效"
    );
    let start = if pointer == 0 { file_end } else { pointer };
    ensure!(
        (data + data_size..=file_end).contains(&start),
        "DSF 标签指针超出范围或落在音频块内"
    );
    let (tag, old_end) = if pointer == 0 {
        (Tag::new(), file_end)
    } else {
        load_tag(source, start..file_end)?
    };
    let bytes = encode(tag, update)?;
    copy_range(source, output, 0..start)?;
    output.write_all(&bytes)?;
    copy_range(source, output, old_end..file_end)?;
    let new_end = output.stream_position()?;
    output.seek(SeekFrom::Start(12))?;
    output.write_u64::<LittleEndian>(new_end)?;
    output.write_u64::<LittleEndian>(start)?;
    Ok(())
}

fn write_dff(
    source: &mut File,
    output: &mut File,
    size: u64,
    update: impl FnOnce(&mut Tag),
) -> Result<()> {
    let file_end = source.metadata()?.len();
    ensure!(
        (4..=file_end.saturating_sub(12)).contains(&size),
        "DFF 容器长度无效"
    );
    let form_end = 12 + size;
    let mut outer = None;
    let mut inner = None;
    dff_chunks(source, 16..form_end, |file, id, range| {
        match &id {
            b"ID3 " => outer = Some(range),
            b"PROP" if range.end - range.start >= 4 && &fourcc(file)? == b"SND " => {
                dff_chunks(file, range.start + 4..range.end, |_, id, range| {
                    if &id == b"ID3 " {
                        inner = Some(range);
                    }
                    Ok(())
                })?;
            }
            _ => {}
        }
        Ok(())
    })?;
    let tag = match outer.as_ref().or(inner.as_ref()) {
        Some(range) => load_tag(source, range.clone())?.0,
        None => Tag::new(),
    };
    let bytes = encode(tag, update)?;
    let new_size = bytes.len() as u64;
    let mut insert = form_end;
    if let Some(range) = outer {
        let old_size = range.end - range.start;
        let old_end = range
            .end
            .checked_add(old_size % 2)
            .context("DFF 标签边界溢出")?;
        ensure!(old_end <= form_end, "DFF 标签缺少对齐字节");
        if old_end == form_end {
            insert = range.start - 12;
        } else if new_size <= old_size {
            // 原块能容纳新标签时保留分配长度，后续音频和 DST 索引的位置均不变。
            copy_range(source, output, 0..range.start)?;
            output.write_all(&bytes)?;
            io::copy(&mut io::repeat(0).take(old_size - new_size), output)?;
            copy_range(source, output, range.end..file_end)?;
            return Ok(());
        } else {
            // 原位置不足时用等长填充块占位，将新标签放到 FRM8 末尾。
            copy_range(source, output, 0..range.start - 12)?;
            output.write_all(b"JUNK")?;
            output.write_u64::<BigEndian>(old_size)?;
            io::copy(&mut io::repeat(0).take(old_end - range.start), output)?;
            copy_range(source, output, old_end..form_end)?;
        }
    }
    if output.stream_position()? == 0 {
        copy_range(source, output, 0..insert)?;
    }
    output.write_all(b"ID3 ")?;
    output.write_u64::<BigEndian>(new_size)?;
    output.write_all(&bytes)?;
    if !new_size.is_multiple_of(2) {
        output.write_all(&[0])?;
    }
    let new_size = output.stream_position()? - 12;
    copy_range(source, output, form_end..file_end)?;
    output.seek(SeekFrom::Start(4))?;
    output.write_u64::<BigEndian>(new_size)?;
    Ok(())
}
