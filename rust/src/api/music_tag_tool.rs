mod dsd;

use image::codecs::jpeg::JpegEncoder;
use image::{load_from_memory, ImageFormat};
use lofty::config::{ParseOptions, ParsingMode, WriteOptions};
use lofty::error::{ErrorKind as LoftyErrorKind, LoftyError};
use lofty::file::{TaggedFile, TaggedFileExt};
use lofty::picture::{MimeType, Picture, PictureType};
use lofty::prelude::{Accessor, AudioFile, ItemKey, TagExt};
use lofty::probe::Probe;
use lofty::tag::{Tag, TagItem};
use std::borrow::Cow;
use std::fs;
use std::fs::File;
use std::io::Cursor;
use std::io::ErrorKind as IoErrorKind;
use std::path::Path;
use std::time::Duration;
use windows::core::HSTRING;
use windows::Storage::StorageFile;

fn get_duration_with_win(path: impl AsRef<Path>) -> Result<f32, windows::core::Error> {
    let path_str = path.as_ref().to_str().unwrap_or("");
    let hstring_path = HSTRING::from(path_str);

    let storage_file = StorageFile::GetFileFromPathAsync(&hstring_path)?.get()?;

    let music_properties = storage_file
        .Properties()?
        .GetMusicPropertiesAsync()?
        .get()?;

    let duration: Duration = music_properties.Duration()?.into();
    let duration: f32 = duration.as_secs_f32();

    Ok(duration)
}

pub struct EditableMetadata {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub genre: Option<String>,
}

pub struct AudioMetadata {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub track_number: u32,
    pub genre: String,
    pub duration: f32,
    pub bitrate: Option<u32>,
    pub sample_rate: Option<u32>,
    pub bit_depth: u8,
    pub channels: u8,
    pub track_gain: f32,
    pub track_peak: f32,
    pub path: String,
}

fn handle_get_eof_error(err: LoftyError, path: &Path, options: ParseOptions) -> Option<TaggedFile> {
    match err.kind() {
        LoftyErrorKind::Io(inner) if inner.kind() == IoErrorKind::UnexpectedEof => {
            let mut file = File::open(path).ok()?;
            Probe::new(&mut file)
                .options(options)
                .guess_file_type()
                .ok()?
                .read()
                .ok()
        }
        _ => {
            println!("Error Get Cover: {:?}", err.kind());
            None
        }
    }
}

fn parse_gain(s: &str) -> f32 {
    let clean = s
        .replace(" dB", "")
        .replace("db", "")
        .replace("DB", "")
        .trim()
        .to_string();
    clean.parse::<f32>().unwrap_or(0.0)
}

fn parse_peak(s: &str) -> f32 {
    s.trim().parse::<f32>().unwrap_or(1.0)
}

impl AudioMetadata {
    fn new(path: String) -> Self {
        let path_ = Path::new(&path);
        AudioMetadata {
            title: path_
                .file_stem()
                .unwrap_or("UNKNOWN".as_ref())
                .to_string_lossy()
                .to_string(),
            artist: "UNKNOWN".to_string(),
            album: "UNKNOWN".to_string(),
            track_number: 0,
            genre: "UNKNOWN".to_string(),
            duration: 0.0,
            bitrate: Some(0),
            sample_rate: Some(0),
            bit_depth: 16,
            channels: 1,
            track_gain: 0.0,
            track_peak: 1.0,
            path: path_.to_string_lossy().to_string(),
        }
    }

    fn get_tag(path: &Path) -> anyhow::Result<Tag> {
        let mut permissions = fs::metadata(path)?.permissions();
        if permissions.readonly() {
            #[allow(clippy::permissions_set_readonly_false)]
            permissions.set_readonly(false);
            fs::set_permissions(path, permissions)?;
        }
        let tagged = Probe::open(path)?
            .options(ParseOptions::new().parsing_mode(ParsingMode::Relaxed))
            .guess_file_type()?
            .read()?;
        Ok(tagged
            .primary_tag()
            .or_else(|| tagged.first_tag())
            .cloned()
            .unwrap_or_else(|| Tag::new(tagged.primary_tag_type())))
    }

    fn save_edit(
        path: &Path,
        edit_id3: impl FnOnce(&mut id3::Tag),
        edit_other: impl FnOnce(&mut Tag),
    ) -> anyhow::Result<()> {
        if !dsd::edit(path, edit_id3)? {
            let mut tag = Self::get_tag(path)?;
            edit_other(&mut tag);
            tag.save_to_path(path, WriteOptions::default())?;
        }
        Ok(())
    }

    fn render_tags(path: String) -> Self {
        let path_ = Path::new(&path);
        let options = ParseOptions::new()
            .parsing_mode(ParsingMode::Relaxed)
            .read_cover_art(false)
            .read_properties(true)
            .read_tags(true);

        let mut file = match File::open(path_) {
            Ok(f) => f,
            Err(err) => {
                println!("Error opening file: {:?}", err.kind());
                return Self::new(path);
            }
        };

        match dsd::read(&mut file) {
            Ok(Some(audio)) => return audio.metadata(path),
            Ok(None) => {}
            Err(err) => {
                eprintln!("读取 DSD 元数据失败：{err}");
                return Self::new(path);
            }
        }

        let tagged_file = match Probe::new(&mut file).options(options).guess_file_type() {
            Ok(v) => match v.read() {
                Ok(f) => f,
                Err(err) => {
                    println!("Error reading file: {:?}", err.kind());
                    return Self::new(path);
                }
            },
            Err(err) => {
                println!("Error guessing/reading TaggedFile: {:?}", err.kind());
                return Self::new(path);
            }
        };

        let properties = tagged_file.properties();

        let primary_duration = properties.duration();

        let duration: f32 = if primary_duration == Duration::ZERO {
            get_duration_with_win(path_).unwrap_or(0.0)
        } else {
            primary_duration.as_secs_f32()
        };

        if let Some(tag) = tagged_file
            .primary_tag()
            .or_else(|| tagged_file.first_tag())
        {
            let artist_strs: Vec<_> = tag.get_strings(&ItemKey::TrackArtist).collect();
            let artist = if artist_strs.is_empty() {
                Cow::Borrowed("UNKNOWN").to_string()
            } else {
                artist_strs.join("/")
            };

            let track_number = tag.track().unwrap_or(0);

            let track_gain = tag
                .get_string(&ItemKey::ReplayGainTrackGain)
                .map(parse_gain)
                .filter(|&g| g != 0.0)
                .or_else(|| {
                    tag.get_string(&ItemKey::ReplayGainAlbumGain)
                        .map(parse_gain)
                })
                .unwrap_or(0.0);

            let track_peak = tag
                .get_string(&ItemKey::ReplayGainTrackPeak)
                .map(parse_peak)
                .filter(|&p| p != 1.0)
                .or_else(|| {
                    tag.get_string(&ItemKey::ReplayGainAlbumPeak)
                        .map(parse_peak)
                })
                .unwrap_or(1.0);

            return AudioMetadata {
                title: tag
                    .title()
                    .unwrap_or(
                        path_
                            .file_stem()
                            .unwrap_or("UNKNOWN".as_ref())
                            .to_string_lossy(),
                    )
                    .to_string(),
                artist,
                album: tag.album().unwrap_or(Cow::Borrowed("UNKNOWN")).to_string(),
                track_number,
                genre: tag.genre().unwrap_or(Cow::Borrowed("UNKNOWN")).to_string(),
                duration,
                bitrate: properties.audio_bitrate(),
                sample_rate: properties.sample_rate(),
                bit_depth: properties.bit_depth().unwrap_or(16),
                channels: properties.channels().unwrap_or(1),
                track_gain,
                track_peak,
                path: path_.to_string_lossy().to_string(),
            };
        }

        AudioMetadata {
            title: path_
                .file_stem()
                .unwrap_or("UNKNOWN".as_ref())
                .to_string_lossy()
                .to_string(),
            artist: "UNKNOWN".to_string(),
            album: "UNKNOWN".to_string(),
            track_number: 0,
            genre: "UNKNOWN".to_string(),
            duration,
            bitrate: properties.audio_bitrate(),
            sample_rate: properties.sample_rate(),
            bit_depth: properties.bit_depth().unwrap_or(16),
            channels: properties.channels().unwrap_or(1),
            track_gain: 0.0,
            track_peak: 1.0,
            path: path_.to_string_lossy().to_string(),
        }
    }

    fn get_cover(path: String) -> Option<Vec<u8>> {
        let path_ = Path::new(&path);

        let options = ParseOptions::new()
            .parsing_mode(ParsingMode::Relaxed)
            .read_cover_art(true)
            .read_properties(false)
            .read_tags(true);

        let mut file = match File::open(path_) {
            Ok(f) => f,
            Err(_) => return None,
        };

        if let Some(audio) = dsd::read(&mut file).ok()? {
            return audio.cover();
        }

        let tagged_file = match Probe::new(&mut file).options(options).guess_file_type() {
            Ok(v) => match v.read() {
                Ok(f) => f,
                Err(err) => handle_get_eof_error(err, path_, options)?,
            },
            Err(err) => handle_get_eof_error(err.into(), path_, options)?,
        };

        if let Some(tag) = tagged_file
            .primary_tag()
            .or_else(|| tagged_file.first_tag())
        {
            if let Some(pic) = tag.pictures().first() {
                return Some(Vec::from(pic.data()));
            };
        }
        None
    }

    fn edit_tags(path: String, data: EditableMetadata) -> anyhow::Result<()> {
        Self::save_edit(
            Path::new(&path),
            |tag| {
                use id3::TagLike;
                if let Some(value) = &data.title {
                    tag.set_title(value.as_str());
                }
                if let Some(value) = &data.artist {
                    tag.set_artist(value.as_str());
                }
                if let Some(value) = &data.album {
                    tag.set_album(value.as_str());
                }
                if let Some(value) = &data.genre {
                    tag.set_genre(value.as_str());
                }
            },
            |tag| {
                if let Some(value) = &data.title {
                    tag.set_title(value.clone());
                }
                if let Some(value) = &data.artist {
                    tag.set_artist(value.clone());
                }
                if let Some(value) = &data.album {
                    tag.set_album(value.clone());
                }
                if let Some(value) = &data.genre {
                    tag.set_genre(value.clone());
                }
            },
        )
    }

    fn edit_cover(path: String, src: Vec<u8>) -> anyhow::Result<()> {
        let image = load_from_memory(&src)?;
        let image = if image.width() > 1000 || image.height() > 1000 {
            image.thumbnail(1000, 1000)
        } else {
            image
        };
        let mut jpeg = Vec::new();
        image
            .into_rgb8()
            .write_to(&mut Cursor::new(&mut jpeg), ImageFormat::Jpeg)?;
        Self::save_edit(
            Path::new(&path),
            |tag| {
                use id3::frame::{Picture, PictureType};
                use id3::TagLike;
                tag.remove_picture_by_type(PictureType::CoverFront);
                tag.add_frame(Picture {
                    picture_type: PictureType::CoverFront,
                    mime_type: "image/jpeg".into(),
                    description: String::new(),
                    data: jpeg.clone(),
                });
            },
            |tag| {
                tag.set_picture(
                    0,
                    Picture::new_unchecked(
                        PictureType::CoverFront,
                        Some(MimeType::Jpeg),
                        None,
                        jpeg.clone(),
                    ),
                );
            },
        )
    }

    fn get_embedded_lyric(path: String) -> Option<String> {
        let path_ = Path::new(&path);
        let options = ParseOptions::new()
            .parsing_mode(ParsingMode::Relaxed)
            .read_cover_art(false)
            .read_properties(false)
            .read_tags(true);

        let mut file = match File::open(path_) {
            Ok(f) => f,
            Err(err) => {
                println!("Error opening file for lyric: {:?}", err.kind());
                return None;
            }
        };

        if let Some(audio) = dsd::read(&mut file).ok()? {
            return audio.lyric();
        }

        let tagged_file = match Probe::new(&mut file).options(options).guess_file_type() {
            Ok(v) => match v.read() {
                Ok(f) => f,
                Err(err) => {
                    println!("Error reading file: {:?}", err.kind());
                    return None;
                }
            },
            Err(err) => {
                println!("Error reading TaggedFile: {:?}", err.kind());
                return None;
            }
        };

        if let Some(tag) = tagged_file
            .primary_tag()
            .or_else(|| tagged_file.first_tag())
        {
            let lyric_items = tag.get_items(&ItemKey::Lyrics).collect::<Vec<&TagItem>>();
            for item in lyric_items {
                if let Some(lyric) = item.value().text() {
                    return Some(lyric.to_string());
                }
            }
        }
        None
    }

    fn edit_embedded_lyric(path: String, lyric: String) -> anyhow::Result<()> {
        Self::save_edit(
            Path::new(&path),
            |tag| {
                use id3::frame::Lyrics;
                use id3::TagLike;
                if lyric.trim().is_empty() {
                    tag.remove_all_lyrics();
                }
                // 保留正在编辑的歌词语言和描述，以及其他译文的顺序。
                if let Some(frame) = tag
                    .frames_vec_mut()
                    .iter_mut()
                    .find(|f| f.content().lyrics().is_some())
                {
                    let old = frame.content().lyrics().unwrap();
                    *frame = Lyrics {
                        lang: old.lang.clone(),
                        description: old.description.clone(),
                        text: lyric.clone(),
                    }
                    .into();
                } else {
                    tag.add_frame(Lyrics {
                        lang: "und".into(),
                        description: String::new(),
                        text: lyric.clone(),
                    });
                }
            },
            |tag| {
                tag.insert_text(ItemKey::Lyrics, lyric.clone());
            },
        )
    }
}

#[flutter_rust_bridge::frb]
pub enum CoverQuality {
    Low,
    Middle,
    High,
}

#[flutter_rust_bridge::frb]
pub fn get_metadata(path: String) -> AudioMetadata {
    AudioMetadata::render_tags(path)
}

#[flutter_rust_bridge::frb]
pub fn get_cover(path: String, size_flag: CoverQuality) -> Option<Vec<u8>> {
    if let Some(image_data) = AudioMetadata::get_cover(path) {
        let image_data = match load_from_memory(image_data.as_slice()) {
            Ok(v) => v,
            Err(err) => {
                println!("Error get cover: {}", err);
                return None;
            }
        };

        let (cover_width, cover_height) = match size_flag {
            CoverQuality::Low => (200, 200),
            CoverQuality::Middle => (600, 600),
            CoverQuality::High => (1000, 1000),
        };

        let image_data = if image_data.width() <= cover_width && image_data.height() <= cover_height
        {
            image_data
        } else {
            image_data.thumbnail(cover_width, cover_height)
        };

        let mut cursor = Cursor::new(Vec::with_capacity(64 * 1024));
        let encoder = JpegEncoder::new_with_quality(&mut cursor, 85);

        image_data
            .into_rgb8()
            .write_with_encoder(encoder)
            .map(|_| cursor.into_inner())
            .inspect_err(|err| eprintln!("Error resize cover: {err}"))
            .ok()
    } else {
        None
    }
}

#[flutter_rust_bridge::frb]
pub fn edit_tags(path: String, data: EditableMetadata) -> anyhow::Result<()> {
    AudioMetadata::edit_tags(path, data)
}

#[flutter_rust_bridge::frb]
pub fn edit_cover(path: String, src: Vec<u8>) -> anyhow::Result<()> {
    AudioMetadata::edit_cover(path, src)
}

#[flutter_rust_bridge::frb]
pub fn get_embedded_lyric(path: String) -> Option<String> {
    AudioMetadata::get_embedded_lyric(path)
}

#[flutter_rust_bridge::frb]
pub fn edit_embedded_lyric(path: String, lyric: String) -> anyhow::Result<()> {
    AudioMetadata::edit_embedded_lyric(path, lyric)
}
