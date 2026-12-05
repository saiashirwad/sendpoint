use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};

use candle_core::{DType, Device};
use qwen3_asr::{AudioInput, Batch, LoadOptions, Qwen3Asr, TranscribeOptions};

pub struct QwenAsrEngine {
    asr: Qwen3Asr,
}

fn set_error(err_out: *mut *mut c_char, msg: &str) {
    if !err_out.is_null() {
        if let Ok(c_str) = CString::new(msg.replace('\0', "")) {
            unsafe {
                *err_out = c_str.into_raw();
            }
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn sp_asr_version() -> i32 {
    1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_asr_load(
    model_id: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut QwenAsrEngine {
    let result = catch_unwind(AssertUnwindSafe(move || {
        if model_id.is_null() {
            set_error(err_out, "model_id is null");
            return std::ptr::null_mut();
        }
        let c_str = unsafe { CStr::from_ptr(model_id) };
        let model_str = match c_str.to_str() {
            Ok(s) => s,
            Err(e) => {
                set_error(err_out, &format!("Invalid UTF-8 in model_id: {}", e));
                return std::ptr::null_mut();
            }
        };

        let (device, dtype) = match Device::new_metal(0) {
            Ok(dev) => (dev, DType::F16),
            Err(_) => (Device::Cpu, DType::F32),
        };

        let asr = match Qwen3Asr::from_pretrained(
            model_str,
            &device,
            &LoadOptions {
                dtype,
                use_flash_attn: false,
            },
        ) {
            Ok(a) => a,
            Err(e) => {
                set_error(err_out, &format!("Failed to load Qwen3Asr model: {}", e));
                return std::ptr::null_mut();
            }
        };

        // Warm up Metal kernels with a 0.2s silent buffer (3200 samples at 16kHz)
        let warmup = [0.0f32; 3200];
        let _ = asr.transcribe(
            vec![AudioInput::Waveform {
                samples: &warmup,
                sample_rate: 16000,
            }],
            TranscribeOptions {
                context: Batch::one(String::new()),
                max_new_tokens: 4,
                ..Default::default()
            },
        );

        Box::into_raw(Box::new(QwenAsrEngine { asr }))
    }));

    match result {
        Ok(ptr) => ptr,
        Err(_) => {
            set_error(err_out, "Panic caught in sp_asr_load");
            std::ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_asr_transcribe(
    engine: *mut QwenAsrEngine,
    samples: *const f32,
    len: usize,
    sample_rate: u32,
    context: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(move || {
        if engine.is_null() {
            set_error(err_out, "engine is null");
            return std::ptr::null_mut();
        }
        if len > 0 && samples.is_null() {
            set_error(err_out, "samples is null while len > 0");
            return std::ptr::null_mut();
        }

        let slice = if len == 0 || samples.is_null() {
            &[]
        } else {
            unsafe { std::slice::from_raw_parts(samples, len) }
        };

        let ctx_str = if context.is_null() {
            String::new()
        } else {
            unsafe { CStr::from_ptr(context).to_string_lossy().into_owned() }
        };

        let engine_ref = unsafe { &*engine };

        let transcripts = match engine_ref.asr.transcribe(
            vec![AudioInput::Waveform {
                samples: slice,
                sample_rate,
            }],
            TranscribeOptions {
                context: Batch::one(ctx_str),
                max_new_tokens: 512,
                ..Default::default()
            },
        ) {
            Ok(t) => t,
            Err(e) => {
                set_error(err_out, &format!("Transcription failed: {}", e));
                return std::ptr::null_mut();
            }
        };

        let texts: Vec<String> = transcripts
            .into_iter()
            .map(|t| t.text.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();

        let combined = texts.join(" ");

        match CString::new(combined.replace('\0', "")) {
            Ok(c) => c.into_raw(),
            Err(e) => {
                set_error(err_out, &format!("Failed to create CString from transcription: {}", e));
                std::ptr::null_mut()
            }
        }
    }));

    match result {
        Ok(ptr) => ptr,
        Err(_) => {
            set_error(err_out, "Panic caught in sp_asr_transcribe");
            std::ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_asr_free(engine: *mut QwenAsrEngine) {
    if !engine.is_null() {
        let _ = unsafe { Box::from_raw(engine) };
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn sp_asr_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = unsafe { CString::from_raw(ptr) };
    }
}
