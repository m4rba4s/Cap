use cap_enc_ffmpeg::segmented_stream::{SegmentedVideoEncoder, SegmentedVideoEncoderConfig};
use cap_media_info::VideoInfo;
use std::time::{Duration, Instant};

fn frame(width: u32, height: u32, shade: u8) -> ffmpeg::frame::Video {
    let mut frame = ffmpeg::frame::Video::new(ffmpeg::format::Pixel::NV12, width, height);
    for plane in 0..frame.planes() {
        let data = frame.data_mut(plane);
        for (i, byte) in data.iter_mut().enumerate() {
            *byte = if plane == 0 {
                shade.wrapping_add((i % 251) as u8)
            } else {
                128
            };
        }
    }
    frame
}

fn media_bytes(dir: &std::path::Path) -> u64 {
    std::fs::read_dir(dir)
        .unwrap()
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().contains(".m4s"))
        .map(|e| e.metadata().map(|m| m.len()).unwrap_or(0))
        .sum()
}

fn run(label: &str, interval: Duration, count: u32, change: bool) {
    let dir = tempfile::tempdir().unwrap();
    let info = VideoInfo {
        pixel_format: cap_media_info::Pixel::NV12,
        width: 1920,
        height: 1080,
        time_base: ffmpeg::Rational(1, 1_000_000),
        frame_rate: ffmpeg::Rational(60, 1),
    };
    let mut encoder = SegmentedVideoEncoder::init_with_timed_fragments(
        dir.path().to_path_buf(),
        info,
        SegmentedVideoEncoderConfig::default(),
        true,
    )
    .unwrap();
    println!(
        "== {label}: encoder={}",
        encoder.current_encoder().map(|e| e.codec_name()).unwrap_or_default()
    );
    let start = Instant::now();
    for i in 0..count {
        let target = interval * i;
        if let Some(wait) = target.checked_sub(start.elapsed()) {
            std::thread::sleep(wait);
        }
        let shade = if change { (i * 7) as u8 } else { 40 };
        encoder.queue_frame(frame(1920, 1080, shade), target).unwrap();
        println!(
            "{label} frame={i} t={:.2}s in_codec={} packets={} media_bytes={}",
            start.elapsed().as_secs_f64(),
            encoder.frames_in_codec(),
            encoder.packets_written(),
            media_bytes(dir.path())
        );
    }
    std::thread::sleep(Duration::from_secs(2));
    println!(
        "{label} idle+2s in_codec={} packets={} media_bytes={}",
        encoder.frames_in_codec(),
        encoder.packets_written(),
        media_bytes(dir.path())
    );
}

fn main() {
    ffmpeg::init().unwrap();
    run("static-1fps", Duration::from_secs(1), 14, false);
    run("changing-1fps", Duration::from_secs(1), 14, true);
    run("changing-60fps", Duration::from_micros(16_667), 300, true);
}
