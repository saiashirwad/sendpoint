///|
/// Map the user preferences to the library's text profile.
pub fn transcript_text(text : String, heard~ : Bool, config : Config) -> String {
  @text.render(
    text,
    Dictation,
    heard~,
    english=config.voice_model is ParakeetEn,
    strip_fillers=config.remove_fillers,
    replacements=config.replacements,
  )
}
