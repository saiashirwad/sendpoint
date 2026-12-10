///|
/// Crash recovery for a take (see `core/recovery.mbt`). While a take whose
/// words become notes runs, `take.json` lists its unsaved parts and the stub
/// spools its audio to `take.pcm`; both go once the take's notes are saved.
/// A launch that finds them moves them to `recovering-take.*` (so a new take
/// cannot write over them), decodes the audio once voice is ready, and adds
/// the notes.

///|
fn take_doc_path(data_dir : String) -> String {
  "\{data_dir}/take.json"
}

///|
/// Where the stub spools each take's audio.
pub fn take_spool_path(data_dir : String) -> String {
  "\{data_dir}/take.pcm"
}

///|
fn recovering_doc_path(data_dir : String) -> String {
  "\{data_dir}/recovering-take.json"
}

///|
fn recovering_spool_path(data_dir : String) -> String {
  "\{data_dir}/recovering-take.pcm"
}

///|
/// Keep `take.json` in step with the take's unsaved parts, and delete the
/// spooled audio once a take ends with nothing left to recover (a held talk
/// take's audio goes as soon as it is pasted).
fn[H] AppController::sync_take_doc(self : AppController[H]) -> Unit {
  let parts = self.world.mode.pending_parts()
  let doc = if parts.is_empty() {
    None
  } else {
    Some(@core.recovery_json(parts))
  }
  if doc != self.take_doc {
    self.take_doc = doc
    match doc {
      Some(text) =>
        write_text_atomic(take_doc_path(self.data_dir), text) catch {
          err => @sys.sp_eprintln("take recovery save failed: \{err}")
        }
      None => rm_rf(take_doc_path(self.data_dir))
    }
  }
  if self.world.mode is (Recording(_, ..) | Transcribing(_, ..)) {
    self.spooling = true
  } else if self.spooling && doc is None {
    self.spooling = false
    rm_rf(take_spool_path(self.data_dir))
  }
}

///|
/// At launch, before any take: find a take the last run did not finish (or a
/// recovery it did not finish) and set it aside to be decoded.
pub fn[H] AppController::find_interrupted_take(self : AppController[H]) -> Unit {
  let dir = self.data_dir
  let set_aside = read_text_file(recovering_doc_path(dir)) is Some(_)
  if !set_aside && read_text_file(take_doc_path(dir)) is Some(_) {
    // The spool first: a set-aside document never names audio it lacks.
    try {
      move_file(take_spool_path(dir), recovering_spool_path(dir))
      move_file(take_doc_path(dir), recovering_doc_path(dir))
    } catch {
      err => {
        // Left where it is; the next launch tries again.
        @sys.sp_eprintln("take recovery: could not set aside: \{err}")
        return
      }
    }
  } else if !set_aside {
    // Audio of a take that left nothing to recover.
    rm_rf(take_spool_path(dir))
  }
  guard read_text_file(recovering_doc_path(dir)) is Some(text) else { return }
  match @core.parse_recovery_json(text) {
    Ok(parts) => self.interrupted = parts
    Err(warning) => {
      @sys.sp_eprintln("take recovery: \{warning}; dropping it")
      self.drop_interrupted()
    }
  }
}

///|
/// The interrupted take to decode now, once voice is ready: its spool, the
/// frame its first unsaved part starts at, and where the others start. Asked
/// once; `None` when there is none.
pub fn[H] AppController::take_interrupted(
  self : AppController[H],
) -> (String, Int32, Array[Int32])? {
  guard !self.interrupted.is_empty() && !self.recovering else { return None }
  self.recovering = true
  let froms = self.interrupted.map(fn(p) { p.from_frame })
  Some((recovering_spool_path(self.data_dir), froms[0], froms[1:].to_owned()))
}

///|
/// The interrupted take's audio decoded: one transcript per part. Without a
/// voice model (`ok` false) it stays set aside for the next launch.
pub fn[H : Host] AppController::on_take_recovered(
  self : AppController[H],
  ok~ : Bool,
  heard~ : Bool,
  parts : Array[String],
) -> Unit {
  guard self.recovering else { return }
  self.recovering = false
  guard ok else { return }
  let pending = self.interrupted
  self.drop_interrupted()
  self.send(@core.Recovered(pending, heard~, parts))
}

///|
fn[H] AppController::drop_interrupted(self : AppController[H]) -> Unit {
  self.interrupted = []
  rm_rf(recovering_doc_path(self.data_dir))
  rm_rf(recovering_spool_path(self.data_dir))
}
