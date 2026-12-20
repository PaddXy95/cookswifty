import Elementary

/// A line icon as inline SVG in the current text color (decorative: `aria-hidden`).
struct Icon: HTML {
    enum Name: String {
        case book, dice, plus, user, users, menu, search, clock, edit, screen, camera, bowl, share
    }

    let name: Name
    var size = 20

    private var paths: String {
        switch name {
        case .book: #"<path d="M5 4.5h10a3 3 0 0 1 3 3v12H8a3 3 0 0 1-3-3v-12Z"/><path d="M5 16.5a3 3 0 0 1 3-3h10"/>"#
        case .dice: #"<rect x="3.5" y="3.5" width="17" height="17" rx="3.5"/><circle cx="8.5" cy="8.5" r="1.2" fill="currentColor"/><circle cx="15.5" cy="15.5" r="1.2" fill="currentColor"/><circle cx="12" cy="12" r="1.2" fill="currentColor"/>"#
        case .plus: #"<path d="M12 5v14M5 12h14"/>"#
        case .user: #"<circle cx="12" cy="8.5" r="3.7"/><path d="M5 20c.8-3.6 3.6-5.6 7-5.6s6.2 2 7 5.6"/>"#
        case .users: #"<circle cx="9" cy="8.5" r="3.2"/><path d="M3.5 19c.6-3 2.8-4.8 5.5-4.8s4.9 1.8 5.5 4.8"/><path d="M16 5.6a3 3 0 0 1 0 5.8M17.5 14.6c1.6.6 2.7 2.1 3 4.4"/>"#
        case .menu: #"<path d="M4 7h16M4 12h16M4 17h16"/>"#
        case .search: #"<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>"#
        case .clock: #"<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>"#
        case .share: #"<path d="M12 3v12"/><path d="m8 7 4-4 4 4"/><path d="M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7"/>"#
        case .edit: #"<path d="M4 20h4L19 9l-4-4L4 16v4Z"/><path d="m13.5 6.5 4 4"/>"#
        case .screen: #"<rect x="6.5" y="2.5" width="11" height="19" rx="2.5"/><path d="M10.5 18.5h3"/>"#
        case .camera: #"<path d="M4 8.5a2 2 0 0 1 2-2h2l1.5-2h5L16 6.5h2a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8.5Z"/><circle cx="12" cy="12.5" r="3.3"/>"#
        case .bowl: #"<path d="M3.5 11.5h17a8.5 8.5 0 0 1-17 0Z"/><path d="M9 7.5c0-1.2 1-1.6 1-2.8M13 7.5c0-1.2 1-1.6 1-2.8"/>"#
        }
    }

    var body: some HTML {
        HTMLRaw(#"<svg class="icon" width="\#(size)" height="\#(size)" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">\#(paths)</svg>"#)
    }
}
