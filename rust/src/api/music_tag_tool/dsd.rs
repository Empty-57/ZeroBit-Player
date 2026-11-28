use super::{parse_gain, parse_peak, AudioMetadata};
use byteorder::{BigEndian, LittleEndian, ReadBytesExt};
use id3::{frame::PictureType, Tag, TagLike};
use std::io::{self, Cursor, Read, Seek, SeekFrom};
use std::ops::Range;

mod write;
pub(super) use write::edit;

pub(super) struct DsdAudio {
    tag: Option<Tag>,
    property_tag: Option<Tag>,
    native_title: Option<String>,
    native_artist: Option<String>,
    sample_rate: u32,
    channels: u8,
    duration: f64,
    bitrate: Option<u32>,
}

impl DsdAudio {
    fn new() -> Self {
        Self {
            tag: None,
            property_tag: None,
            native_title: None,
            native_artist: None,
            sample_rate: 0,
            channels: 0,
            duration: 0.0,
            bitrate: None,
        }
    }
    fn tags(&self) -> impl Iterator<Item = &Tag> {
        self.tag.iter().chain(&self.property_tag)
    }

    fn text(&self, field: fn(&Tag) -> Option<&str>) -> Option<&str> {
        self.tags().find_map(field)
    }

    fn replay_gain(&self, name: &str) -> Option<&str> {
        self.tags()
            .flat_map(Tag::extended_texts)
            .find(|frame| {
                frame.description.eq_ignore_ascii_case(name) && !frame.value.trim().is_empty()
            })
            .map(|frame| frame.value.as_str())
    }

    pub(super) fn metadata(&self, path: String) -> AudioMetadata {
        let mut result = AudioMetadata::new(path);
        if let Some(title) = self
            .text(TagLike::title)
            .or(self.native_title.as_deref())
            .filter(|s| !s.trim().is_empty())
        {
            result.title = title.to_owned();
        }
        if let Some(artist) = self
            .text(TagLike::artist)
            .or(self.native_artist.as_deref())
            .filter(|s| !s.trim().is_empty())
        {
            result.artist = artist.replace('\0', "/");
        }
        if let Some(album) = self.text(TagLike::album).filter(|s| !s.trim().is_empty()) {
            result.album = album.to_owned();
        }
        if let Some(genre) = self
            .tags()
            .find_map(TagLike::genre_parsed)
            .filter(|s| !s.trim().is_empty())
        {
            result.genre = genre.replace('\0', "/");
        }
        result.track_number = self.tags().find_map(TagLike::track).unwrap_or(0);
        result.track_gain = self
            .replay_gain("REPLAYGAIN_TRACK_GAIN")
            .or_else(|| self.replay_gain("REPLAYGAIN_ALBUM_GAIN"))
            .map(parse_gain)
            .unwrap_or(0.0);
        result.track_peak = self
            .replay_gain("REPLAYGAIN_TRACK_PEAK")
            .or_else(|| self.replay_gain("REPLAYGAIN_ALBUM_PEAK"))
            .map(parse_peak)
            .unwrap_or(1.0);
        result.duration = self.duration as f32;
        result.sample_rate = Some(self.sample_rate);
        result.channels = self.channels;
        result.bit_depth = 1;
        result.bitrate = self.bitrate;
        result
    }

    pub(super) fn cover(&self) -> Option<Vec<u8>> {
        self.tags().find_map(|tag| {
            let picture = tag
                .pictures()
                .filter(|picture| !picture.data.is_empty())
                .min_by_key(|picture| picture.picture_type != PictureType::CoverFront)?;
            Some(picture.data.clone())
        })
    }

    pub(super) fn lyric(&self) -> Option<String> {
        self.tags()
            .flat_map(Tag::lyrics)
            .next()
            .filter(|lyric| !lyric.text.trim().is_empty())
            .map(|lyric| lyric.text.clone())
    }
}

fn invalid(message: &'static str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

fn fourcc(reader: &mut impl Read) -> io::Result<[u8; 4]> {
    let mut id = [0; 4];
    reader.read_exact(&mut id)?;
    Ok(id)
}

enum Container {
    Dsf,
    Dff(u64),
}

/// 未识别为 DSD 时复位，交给后续的通用格式探测器。
fn probe(reader: &mut (impl Read + Seek)) -> io::Result<Option<Container>> {
    match fourcc(reader) {
        Ok(id) if &id == b"DSD " => return Ok(Some(Container::Dsf)),
        Ok(id) if &id == b"FRM8" => {
            let size = reader.read_u64::<BigEndian>()?;
            if &fourcc(reader)? == b"DSD " {
                return Ok(Some(Container::Dff(size)));
            }
        }
        Err(err) if err.kind() != io::ErrorKind::UnexpectedEof => return Err(err),
        _ => {}
    }
    reader.rewind()?;
    Ok(None)
}

pub(super) fn read(reader: &mut (impl Read + Seek)) -> io::Result<Option<DsdAudio>> {
    match probe(reader)? {
        Some(Container::Dsf) => read_dsf(reader).map(Some),
        Some(Container::Dff(size)) => read_dff(reader, size).map(Some),
        None => Ok(None),
    }
}

fn id3_bytes(reader: &mut (impl Read + Seek), range: Range<u64>) -> io::Result<(Vec<u8>, u64)> {
    if range.end.saturating_sub(range.start) < 10 {
        return Err(invalid("ID3 标签头不完整"));
    }
    reader.seek(SeekFrom::Start(range.start))?;
    let mut header = [0; 10];
    reader.read_exact(&mut header)?;
    if &header[..3] != b"ID3" || header[6..].iter().any(|byte| byte & 0x80 != 0) {
        return Err(invalid("ID3 标签头无效"));
    }
    // ID3 长度使用四个七位字节，容器中剩余的填充和音频不属于标签。
    let size = header[6..]
        .iter()
        .fold(0u64, |size, byte| (size << 7) | u64::from(*byte));
    let has_footer = header[3] == 4 && header[5] & 0x10 != 0;
    let total = 10 + size + if has_footer { 10 } else { 0 };
    if total > range.end - range.start {
        return Err(invalid("ID3 标签超出容器范围"));
    }
    let mut bytes = vec![0; 10 + size as usize];
    bytes[..10].copy_from_slice(&header);
    reader.read_exact(&mut bytes[10..])?;
    if has_footer {
        let mut footer = [0; 10];
        reader.read_exact(&mut footer)?;
        if &footer[..3] != b"3DI" || footer[3..] != header[3..] {
            return Err(invalid("ID3 标签尾无效"));
        }
    }
    Ok((bytes, range.start + total))
}

fn read_id3(reader: &mut (impl Read + Seek), range: Range<u64>) -> Option<Tag> {
    let (bytes, _) = id3_bytes(reader, range).ok()?;
    id3::partial_tag_ok(Tag::read_from2(Cursor::new(bytes))).ok()
}

fn channel_count(count: u32) -> io::Result<u8> {
    u8::try_from(count)
        .ok()
        .filter(|n| *n > 0)
        .ok_or_else(|| invalid("DSD 声道数无效"))
}

fn read_dsf(reader: &mut (impl Read + Seek)) -> io::Result<DsdAudio> {
    let header_size = reader.read_u64::<LittleEndian>()?;
    reader.seek_relative(8)?;
    let tag_offset = reader.read_u64::<LittleEndian>()?;
    let file_end = reader.seek(SeekFrom::End(0))?;
    if header_size < 28 || file_end.saturating_sub(header_size) < 52 {
        return Err(invalid("DSF 文件头不完整"));
    }
    reader.seek(SeekFrom::Start(header_size))?;
    let chunk = fourcc(reader)?;
    let fmt_size = reader.read_u64::<LittleEndian>()?;
    if &chunk != b"fmt " || !(52..=file_end - header_size).contains(&fmt_size) {
        return Err(invalid("DSF 格式块无效"));
    }
    reader.seek_relative(12)?;
    let channels = channel_count(reader.read_u32::<LittleEndian>()?)?;
    let sample_rate = reader.read_u32::<LittleEndian>()?;
    // 此处的 1 或 8 表示位序，DSD 的实际位深均为 1。
    reader.seek_relative(4)?;
    let samples = reader.read_u64::<LittleEndian>()?;
    if sample_rate == 0 {
        return Err(invalid("DSF 采样率为零"));
    }
    let tag = if tag_offset >= header_size + fmt_size {
        read_id3(reader, tag_offset..file_end)
    } else {
        None
    };
    Ok(DsdAudio {
        tag,
        sample_rate,
        channels,
        duration: samples as f64 / f64::from(sample_rate),
        bitrate: Some((f64::from(sample_rate) * f64::from(channels) / 1000.0).round() as u32),
        ..DsdAudio::new()
    })
}

/// DSDIFF 的块长度不含 12 字节块头，奇数长度的数据后还有一个对齐字节。
fn dff_chunks<R: Read + Seek>(
    reader: &mut R,
    range: Range<u64>,
    mut visit: impl FnMut(&mut R, [u8; 4], Range<u64>) -> io::Result<()>,
) -> io::Result<()> {
    let mut pos = range.start;
    while pos < range.end {
        if range.end - pos < 12 {
            return Err(invalid("DFF 块头不完整"));
        }
        reader.seek(SeekFrom::Start(pos))?;
        let id = fourcc(reader)?;
        let size = reader.read_u64::<BigEndian>()?;
        let start = pos + 12;
        if size > range.end - start {
            return Err(invalid("DFF 子块超出父块边界"));
        }
        let end = start + size;
        visit(reader, id, start..end)?;
        pos = end.saturating_add(size % 2);
    }
    Ok(())
}

fn dff_text(reader: &mut impl Read, size: u64) -> io::Result<Option<String>> {
    if size < 4 {
        return Ok(None);
    }
    let len = u64::from(reader.read_u32::<BigEndian>()?);
    if len > size - 4 {
        return Ok(None);
    }
    let mut bytes = Vec::new();
    reader.take(len).read_to_end(&mut bytes)?;
    let text = String::from_utf8_lossy(&bytes);
    let text = text.trim_end_matches('\0').trim();
    Ok((!text.is_empty()).then(|| text.to_owned()))
}

fn read_dff(reader: &mut (impl Read + Seek), form_size: u64) -> io::Result<DsdAudio> {
    let file_end = reader.seek(SeekFrom::End(0))?;
    if form_size < 4 || form_size > file_end.saturating_sub(12) {
        return Err(invalid("DFF 容器长度无效"));
    }
    let mut audio = DsdAudio::new();
    let mut raw_size = None;
    let mut dst_size = None;
    dff_chunks(reader, 16..12 + form_size, |reader, id, range| {
        let size = range.end - range.start;
        match &id {
            b"ID3 " => audio.tag = read_id3(reader, range).or(audio.tag.take()),
            b"PROP" if size >= 4 && &fourcc(reader)? == b"SND " => {
                dff_chunks(reader, range.start + 4..range.end, |reader, id, range| {
                    let size = range.end - range.start;
                    match &id {
                        b"FS  " if size >= 4 => {
                            audio.sample_rate = reader.read_u32::<BigEndian>()?
                        }
                        b"CHNL" if size >= 2 => {
                            audio.channels = channel_count(reader.read_u16::<BigEndian>()?.into())?
                        }
                        b"ID3 " => {
                            audio.property_tag =
                                read_id3(reader, range).or(audio.property_tag.take())
                        }
                        _ => {}
                    }
                    Ok(())
                })?;
            }
            b"DIIN" => dff_chunks(reader, range, |reader, id, range| {
                let size = range.end - range.start;
                match &id {
                    b"DITI" => audio.native_title = dff_text(reader, size)?,
                    b"DIAR" => audio.native_artist = dff_text(reader, size)?,
                    _ => {}
                }
                Ok(())
            })?,
            b"DSD " => raw_size = Some(size),
            b"DST " => {
                dst_size = Some(size);
                // DST 的首个子块 FRTE 给出帧数和帧率，无需遍历后续压缩帧。
                if size >= 18 && &fourcc(reader)? == b"FRTE" && reader.read_u64::<BigEndian>()? == 6
                {
                    let frames = reader.read_u32::<BigEndian>()?;
                    let rate = reader.read_u16::<BigEndian>()?;
                    if rate > 0 {
                        audio.duration = f64::from(frames) / f64::from(rate);
                    }
                }
            }
            _ => {}
        }
        Ok(())
    })?;
    if audio.channels == 0 || audio.sample_rate == 0 {
        return Err(invalid("DFF 缺少有效声道数或采样率"));
    }
    let bits_per_second = f64::from(audio.sample_rate) * f64::from(audio.channels);
    if let Some(size) = dst_size {
        if audio.duration > 0.0 {
            audio.bitrate = Some((size as f64 * 8.0 / audio.duration / 1000.0).round() as u32);
        }
    } else if let Some(size) = raw_size {
        audio.duration = size as f64 * 8.0 / bits_per_second;
        audio.bitrate = Some((bits_per_second / 1000.0).round() as u32);
    }
    Ok(audio)
}
