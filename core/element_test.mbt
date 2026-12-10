///|
/// Element notes: anchors from Accessibility chains, and their Markdown.

///|
fn node(
  role : String,
  role_description~ : String = "",
  description~ : String = "",
  title~ : String = "",
  value~ : String = "",
  placeholder~ : String = "",
  help~ : String = "",
  dom_id~ : String = "",
  classes~ : Array[String] = [],
  url~ : String = "",
  document~ : String = "",
  frame~ : @core.AxRect = { x: 10.0, y: 20.0, w: 30.0, h: 40.0, },
) -> @core.AxNode {
  {
    role,
    subrole: "",
    role_description,
    description,
    title,
    value,
    placeholder,
    help,
    identifier: "",
    dom_id,
    classes,
    url,
    document,
    filename: "",
    frame: Some(frame),
  }
}

///|
fn sample_anchor() -> @core.ElementAnchor {
  {
    app: "Helium",
    role: "link",
    label: "Help",
    help: "",
    window: "Discord",
    page: "https://discord.com/channels/@me",
    link: "https://support.discord.com",
    file: "",
    dom: "#app .anchor_R6ReNl",
    frame: { x: 1.5, y: 2.0, w: 30.0, h: 12.25, },
  }
}

///|
test "finder share button inside an unlabelled group" {
  let chain = [
    node("AXButton", role_description="button", description="Share"),
    node("AXGroup", role_description="group"),
    node("AXToolbar", role_description="toolbar"),
    node("AXWindow", role_description="standard window", title="texoport"),
  ]
  let a = @core.element_anchor(app="Finder", chain).unwrap()
  inspect(a.headline(), content="Finder · texoport · button \"Share\"")
  inspect(a.chip(), content="button \"Share\"")
  inspect(a.dom, content="")
  inspect(a.page, content="")
}

///|
test "chromium link with classes inside a web area" {
  let chain = [
    node("AXStaticText", role_description="text", classes=["underlineOnHover_x"]),
    node(
      "AXLink",
      role_description="link",
      title="Help",
      url="https://support.discord.com",
      classes=["anchor_R6ReNl", "flex", "p-2"],
    ),
    node("AXGroup", dom_id="app", classes=[
      "privateChannelsHeaderContainer_Bce46W",
    ]),
    node(
      "AXWebArea",
      role_description="HTML content",
      title="Discord",
      url="https://discord.com/channels/@me",
    ),
    node("AXWindow", title="Discord - Helium", document="https://discord.com/"),
  ]
  // The static text has no label, so the link is chosen.
  let a = @core.element_anchor(app="Helium", chain).unwrap()
  inspect(a.headline(), content="Helium · Discord · link \"Help\"")
  inspect(a.link, content="https://support.discord.com")
  inspect(a.page, content="https://discord.com/channels/@me")
  inspect(a.dom, content="#app .anchor_R6ReNl")
  assert_true(a.help == "")
}

///|
test "electron text area with placeholder and tailwind classes" {
  let chain = [
    node(
      "AXTextArea",
      role_description="text entry area",
      placeholder="Message Claude",
      classes=["tiptap", "ProseMirror", "composer-tiptap", "max-h-52", "block"],
    ),
    node("AXGroup", classes=["flex", "grid", "-m-1", "w-full"]),
    node("AXWebArea", title="Claude", url="https://claude.ai/new"),
    node("AXWindow", title="Claude", document="https://claude.ai/new"),
  ]
  let a = @core.element_anchor(app="Claude", chain).unwrap()
  inspect(a.headline(), content="Claude · text entry area \"Message Claude\"")
  inspect(a.dom, content=".tiptap.ProseMirror.composer-tiptap")
  inspect(
    a.paste_lines().join("\n"),
    content=(
      #|Element: Claude · text entry area "Message Claude"
      #|page: https://claude.ai/new
      #|dom: .tiptap.ProseMirror.composer-tiptap
    ),
  )
}

///|
test "dom keeps the last four tokens, root to leaf" {
  let chain = [
    node("AXButton", description="Go", dom_id="go"),
    node("AXGroup", classes=["a1"]),
    node("AXGroup", dom_id="base-ui-1", classes=["b1", "b2"]),
    node("AXGroup", dom_id="root"),
    node("AXGroup", classes=["c1"]),
    node("AXWebArea", url="https://x.test"),
  ]
  let a = @core.element_anchor(app="X", chain).unwrap()
  inspect(a.dom, content="#root .b1.b2 .a1 #go")
}

///|
test "falls back to the web area, then the window, then nothing" {
  let web = [
    node("AXGroup"),
    node("AXWebArea", title="Page", url="https://p.test"),
    node("AXWindow", title="Win"),
  ]
  let a = @core.element_anchor(app="App", web).unwrap()
  inspect(a.headline(), content="App · Win · page \"Page\"")
  let win = [node("AXGroup"), node("AXWindow", title="Notes")]
  let b = @core.element_anchor(app="App", win).unwrap()
  inspect(b.headline(), content="App · window \"Notes\"")
  assert_true(@core.element_anchor(app="App", []) is None)
  assert_true(@core.element_anchor(app="App", [node("AXGroup")]) is None)
  let no_frame = { ..node("AXButton", description="X"), frame: None, }
  assert_true(@core.element_anchor(app="App", [no_frame]) is None)
}

///|
test "file urls become a decoded path and the file role" {
  let chain = [
    node(
      "AXRow",
      role_description="row",
      title="My Doc é.txt",
      url="file:///Users/me/My%20Doc%20%C3%A9.txt",
    ),
    node("AXWindow", title="Downloads"),
  ]
  let a = @core.element_anchor(app="Finder", chain).unwrap()
  inspect(a.role, content="file")
  inspect(a.file, content="/Users/me/My Doc é.txt")
  inspect(a.link, content="")
}

///|
test "labels are single-line, capped, and fall through the field order" {
  let long = "x".repeat(100)
  let a = @core.element_anchor(app="A", [
    node("AXTextField", value=long, help="Tip\ntext"),
    node("AXWindow"),
  ]).unwrap()
  // A long value is not a label; the help is.
  inspect(a.label, content="Tip text")
  let b = @core.element_anchor(app="A", [
    node("AXButton", title="  a \n  b\t c  "),
    node("AXWindow"),
  ]).unwrap()
  inspect(b.label, content="a b c")
  let c = @core.element_anchor(app="A", [
    node("AXButton", description=long),
    node("AXWindow"),
  ]).unwrap()
  assert_eq(c.label.to_array().length(), 80)
  assert_true(c.label.has_suffix("…"))
  let d = @core.element_anchor(app="A", [
    node("AXButton", title="Go", help="Go"),
    node("AXWindow"),
  ]).unwrap()
  inspect(d.help, content="")
}

///|
test "keep_class drops utilities and keeps component names" {
  let junk = [
    "-translate-x-1/2", "group-data-[side=left]:-right-4", "absolute", "inset-y-0",
    "z-20", "hidden",
  ]
  assert_eq(junk.filter(@core.keep_class), [])
  let mixed = [
    "tiptap", "ProseMirror", "composer-tiptap", "-m-1", "block", "max-h-52",
  ]
  assert_eq(mixed.filter(@core.keep_class), [
    "tiptap", "ProseMirror", "composer-tiptap",
  ])
  assert_true(@core.keep_class("anchor_R6ReNl"))
  assert_true(@core.keep_class("privateChannelsHeaderContainer_Bce46W"))
  assert_true(!@core.keep_class("hover:bg-red"))
  assert_true(!@core.keep_class("p-2"))
  assert_true(@core.keep_class("pretty"))
}

///|
test "keep_dom_id drops generated ids" {
  let dropped = [
    "", "_r_1a_", ":r1:", "base-ui-abc", "radix-:r2:", "headlessui-menu-1", "react-aria123",
    "view_123", "_NS:42", "12345",
  ]
  assert_eq(dropped.filter(@core.keep_dom_id), [])
  assert_true(@core.keep_dom_id("app-mount"))
  assert_true(@core.keep_dom_id("view_model"))
}

///|
test "storage block round-trips through the stack document" {
  let full = sample_anchor()
  let file = {
    ..full,
    role: "file",
    label: "report.pdf",
    link: "",
    page: "",
    dom: "",
    file: "/Users/me/report.pdf",
    window: "",
    help: "Open: it",
  }
  let notes = [
    @core.Note::new(body="check this", element=full),
    @core.Note::new(element=file),
    @core.Note::new(quote="a passage", body="plain"),
    @core.Note::new(body="---\n> not quote", element=full),
  ]
  let text = @core.stack_document(name="Queue", notes~)
  let parsed = @core.parse_stack_document(text[:])
  assert_eq(parsed, notes)
  inspect(
    @core.stack_document(name="Q", notes=[notes[1]]),
    content=(
      #|# Q
      #|
      #|> Element: Helium · file "report.pdf"
      #|> app: Helium
      #|> role: file
      #|> label: report.pdf
      #|> help: Open: it
      #|> file: /Users/me/report.pdf
      #|> frame: 1.5,2,30,12.25
      #|
    ),
  )
}

///|
test "paste output shows the readable block" {
  let notes = [
    @core.Note::new(quote="a passage", body="plain"),
    @core.Note::new(body="spoken words", element=sample_anchor()),
  ]
  inspect(
    @core.export_markdown(notes),
    content=(
      #|> a passage
      #|
      #|plain
      #|
      #|---
      #|
      #|> Element: Helium · Discord · link "Help"
      #|> page: https://discord.com/channels/@me
      #|> link: https://support.discord.com
      #|> dom: #app .anchor_R6ReNl
      #|
      #|spoken words
    ),
  )
}

///|
test "old files and look-alike passages stay passages" {
  let old = "# Queue\n\n> quoted\n\nbody\n\n---\n\njust a body\n"
  let notes = @core.parse_stack_document(old[:])
  assert_eq(notes, [
    @core.Note::new(quote="quoted", body="body"),
    @core.Note::new(body="just a body"),
  ])
  let look = "# Queue\n\n> Element: foo\n> not a key line\n\nbody\n"
  assert_eq(@core.parse_stack_document(look[:]), [
    @core.Note::new(quote="Element: foo\nnot a key line", body="body"),
  ])
  let lone = "# Queue\n\n> Element: foo\n> app: x\n\nbody\n"
  assert_eq(@core.parse_stack_document(lone[:]), [
    @core.Note::new(quote="Element: foo\napp: x", body="body"),
  ])
}

///|
test "keep_class drops generated hashes and more utilities seen in real apps" {
  let bluesky = [
    "css-g5y9jx", "r-13awgt0", "r-1wyvozj", "r-y46g1k", "r-1loqt21",
  ]
  assert_eq(bluesky.filter(@core.keep_class), [])
  let t3 = [
    "surface-grain", "overscroll-y-none", "messages-timeline-scroll", "scrollbar-gutter-both",
    "isolate", "inline-flex", "border",
  ]
  assert_eq(t3.filter(@core.keep_class), [
    "surface-grain", "messages-timeline-scroll",
  ])
  assert_true(@core.keep_class("css-modules"))
  assert_true(@core.keep_class("router-link"))
}
