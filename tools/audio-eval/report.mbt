///|
fn fixed(x : Double, digits : Int32) -> String {
  if !x.is_finite() {
    return "—"
  }
  let scale = @math.pow(10.0, digits.to_double())
  let n = (x.abs() * scale).round().to_int64()
  let sign = if x < 0.0 && n > 0L { "-" } else { "" }
  if digits == 0 {
    return "\{sign}\{n}"
  }
  let unit = scale.to_int64()
  let frac = (n % unit).to_string().pad_start(digits, '0')
  "\{sign}\{n / unit}.\{frac}"
}

///|
struct Report {
  out : StringBuilder
}

///|
/// Echoes as it goes; a full run takes minutes.
fn Report::line(self : Report, text : String) -> Unit {
  println(text)
  self.out.write_string(text + "\n")
}

///|
fn Report::heading(self : Report, text : String) -> Unit {
  self.line("")
  self.line("## \{text}")
}

///|
fn Report::table(
  self : Report,
  title : String,
  header : ArrayView[String],
  rows : ArrayView[Array[String]],
) -> Unit {
  self.line("")
  self.line("**\{title}**")
  self.line("")
  self.line("| " + header.iter().join(" | ") + " |")
  self.line("|" + header.iter().map(_ => "---|").join(""))
  for row in rows {
    self.line("| " + row.iter().join(" | ") + " |")
  }
}

///|
/// Median of five runs. The result keeps the work from being optimised away.
fn median_ms(work : () -> Int32 raise?) -> Double raise? {
  let runs = []
  for _ in 0..<5 {
    runs.push(timed(work).1)
  }
  runs.sort()
  runs[2]
}

///|
fn[T] timed(work : () -> T raise?) -> (T, Double) raise? {
  let start = now()
  let value = work()
  (value, now() - start)
}
