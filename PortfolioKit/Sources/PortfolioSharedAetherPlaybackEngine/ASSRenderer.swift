import AetherEngine
import CoreGraphics
import Foundation
import simd
import SwiftLibass

/// One ASS subtitle track drawn by libass as its file has it: its styles, positions, fonts, signs,
/// drawings, moves and karaoke, a frame at a time.
///
/// AetherEngine hands over the track's header and each raw event line (`ReadOrder,Layer,Style,…,Text`,
/// as Matroska stores them) with its times (`LoadOptions.preserveASSMarkup`), and libass takes them as
/// players take Matroska's: the header as the codec's private data, each line as a chunk. libass skips a
/// chunk whose ReadOrder it has seen, and real files set it to 0 on every line (AetherEngine's
/// `ASSScriptBuilder` says), so that's off, and whoever adds events skips repeats. libass also draws a
/// layer's events in their ReadOrder, which such files leave tied (`add(_:)`).
///
/// Fonts are the file's own (`FontAttachment`s, from memory), else the system's through CoreText, so the
/// TV never builds a fontconfig cache; a font a style names that neither has falls back to
/// `fallbackFamily`, else to whatever CoreText finds for the text.
///
/// libass isn't thread-safe, so everything it's asked happens on one queue of the renderer's own, off the
/// main thread.
final class ASSRenderer: @unchecked Sendable {
    /// A raw event line and when it shows, in seconds on the cues' axis.
    struct Event: Hashable, Sendable {
        let line: String
        let start: Double
        let end: Double
    }

    /// What libass drew at a moment: its images, each one color through a mask of its coverage, in the
    /// order they're laid over each other, their coverage packed into one atlas, a byte a pixel, which the
    /// GPU draws them from in place (`ASSSubtitlesView.Presenter`). Laid into one picture on the CPU
    /// instead, a song's karaoke at 4K took 14 ms a frame on a Mac, a picture as big as everything showing
    /// built and copied to the GPU on every frame.
    struct Frame: Sendable {
        struct Image: Sendable, Equatable {
            /// Where it goes, in pixels from the frame's top leading corner.
            let x: Int
            let y: Int
            let width: Int
            let height: Int
            /// Where its coverage is in the atlas.
            let atlasX: Int
            let atlasY: Int
            /// Its red, green, blue and opacity, from 0 to 1, not premultiplied.
            let color: SIMD4<Float>
        }

        let images: [Image]
        let atlas: Atlas

        /// Where everything it draws is, in pixels from the frame's top leading corner.
        var bounds: CGRect {
            images.reduce(CGRect.null) { $0.union(CGRect(x: $1.x, y: $1.y, width: $1.width, height: $1.height)) }
        }
    }

    enum Rendered: Sendable {
        /// The same as the last frame drawn.
        case unchanged
        /// A new frame, nil with nothing showing.
        case frame(Frame?)
    }

    /// The family drawn where neither the file nor the system has the font a style names: most fansubs'
    /// styles name Arial, which tvOS hasn't.
    static let fallbackFamily = "Helvetica Neue"

    private let queue = DispatchQueue(label: "Portfolio.ASSRenderer", qos: .userInteractive)
    private let library: OpaquePointer
    private let renderer: OpaquePointer
    private let track: UnsafeMutablePointer<ASS_Track>
    /// The frame and the video's sizes libass was last given, in pixels. Only touched on `queue`.
    private var frameSize = (width: Int32(0), height: Int32(0))
    private var storageSize = (width: Int32(0), height: Int32(0))
    private var hasDrawn = false
    /// Each event's ReadOrder as its line gives it, and how many events before it had the same, by libass's
    /// index for it. Only touched on `queue`.
    private var readOrders: [(file: Int32, tie: Int32)] = []
    /// How many events have had each ReadOrder.
    private var readOrderCounts: [Int32: Int32] = [:]
    /// How many events libass's ReadOrders leave room for at each of the file's: an event's is its line's
    /// times this, plus how many before it had the same.
    private var readOrderRoom: Int32 = 1

    /// - Parameters:
    ///   - header: the track's script header (`[Script Info]` and its styles).
    ///   - fonts: the fonts the file carries.
    init?(header: String, fonts: [FontAttachment]) {
        guard let library = ass_library_init() else { return nil }
        // It says what it couldn't find or read, at length, on every frame: nothing here acts on it.
        ass_set_message_cb(library, { _, _, _, _ in }, nil)
        // Fonts a script carries in its own [Fonts] section.
        ass_set_extract_fonts(library, 1)
        for font in fonts {
            font.filename.withCString { name in
                font.data.withUnsafeBytes { data in
                    ass_add_font(library, name, data.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(data.count))
                }
            }
        }
        guard let renderer = ass_renderer_init(library) else {
            ass_library_done(library)
            return nil
        }
        ass_set_fonts(renderer, nil, Self.fallbackFamily, Int32(ASS_FONTPROVIDER_CORETEXT.rawValue), nil, 1)
        guard let track = ass_new_track(library) else {
            ass_renderer_done(renderer)
            ass_library_done(library)
            return nil
        }
        ass_set_check_readorder(track, 0)
        // Matroska often ends its header with a NUL, past which libass reads nothing.
        let header = header.replacingOccurrences(of: "\0", with: "")
        header.withCString { ass_process_codec_private(track, $0, Int32(strlen($0))) }
        self.library = library
        self.renderer = renderer
        self.track = track
    }

    deinit {
        ass_free_track(track)
        ass_renderer_done(renderer)
        ass_library_done(library)
    }

    /// Adds `events` to the track, after whatever it's been asked to do before, in the order they came
    /// from the file.
    ///
    /// libass draws a layer's events in their ReadOrder, and some files give every line the same, 0. It
    /// draws ties in whatever order its sort leaves them, and Apple's isn't stable, so which of them is on
    /// top changed as events came and went: in a song, a syllable's glow covered its own letters or its
    /// neighbor's, then didn't. So events that tie are drawn in the order they're added, as libass draws
    /// them where its sort is stable (glibc's, under mpv on Linux), and the file's order is kept otherwise.
    func add(_ events: [Event]) {
        queue.async { [self] in
            var renumbers = false
            for event in events {
                let index = Int(track.pointee.n_events)
                event.line.withCString { line in
                    ass_process_chunk(
                        track, line, Int32(strlen(line)),
                        Self.milliseconds(event.start), Self.milliseconds(max(0, event.end - event.start))
                    )
                }
                // libass leaves out a line it can't read.
                guard Int(track.pointee.n_events) > index else { continue }
                let file = Self.readOrder(of: event.line)
                let tie = readOrderCounts[file, default: 0]
                readOrderCounts[file] = tie + 1
                readOrders.append((file, tie))
                if let order = Self.readOrder(file: file, tie: tie, room: readOrderRoom) {
                    track.pointee.events[index].ReadOrder = order
                } else {
                    renumbers = true
                }
            }
            if renumbers { renumber() }
        }
    }

    /// The ReadOrder an event's raw line gives it, 0 if it gives none.
    static func readOrder(of line: String) -> Int32 {
        let field = line.prefix { $0 != "," }.trimmingCharacters(in: .whitespaces)
        return max(0, Int32(field) ?? 0)
    }

    /// The ReadOrder libass gets for the event that's the `tie`th with `file` from its line, `room` being
    /// how many each of the file's has; nil if it's out of room.
    static func readOrder(file: Int32, tie: Int32, room: Int32) -> Int32? {
        guard tie < room else { return nil }
        let order = Int64(file) * Int64(room) + Int64(tie)
        return order <= Int64(Int32.max) ? Int32(order) : nil
    }

    /// Gives every event its ReadOrder again with room for the most ties there are, or, if that's more
    /// than libass's ReadOrders hold, its place in the file's order.
    private func renumber() {
        let mostTies = readOrderCounts.values.max() ?? 1
        var room: Int32 = 1
        while room < mostTies, room <= Int32.max / 2 { room *= 2 }
        readOrderRoom = room
        let orders = readOrders.map { Self.readOrder(file: $0.file, tie: $0.tie, room: room) }
        if orders.allSatisfy({ $0 != nil }) {
            for (index, order) in orders.enumerated() { track.pointee.events[index].ReadOrder = order! }
            return
        }
        // Each in a room of its own from now on, so every event added renumbers them all: only for a file
        // whose ReadOrders are both very large and often tied.
        readOrderRoom = 0
        let ranked = readOrders.indices.sorted { (readOrders[$0].file, readOrders[$0].tie) < (readOrders[$1].file, readOrders[$1].tie) }
        for (rank, index) in ranked.enumerated() { track.pointee.events[index].ReadOrder = Int32(clamping: rank) }
    }

    /// Draws what shows at `seconds` in a frame `frameSize` pixels big, over a video `storageSize` pixels
    /// big, then hands it to `completion` on the renderer's queue.
    func render(
        at seconds: Double,
        frameSize: CGSize,
        storageSize: CGSize?,
        completion: @escaping @Sendable (Rendered) -> Void
    ) {
        queue.async { [self] in
            completion(draw(at: seconds, frameSize: frameSize, storageSize: storageSize))
        }
    }

    /// `render(at:frameSize:storageSize:completion:)`, waiting for it.
    func rendered(at seconds: Double, frameSize: CGSize, storageSize: CGSize? = nil) -> Rendered {
        queue.sync { draw(at: seconds, frameSize: frameSize, storageSize: storageSize) }
    }

    /// Where libass takes a time, in milliseconds.
    static func milliseconds(_ seconds: Double) -> Int64 {
        seconds.isFinite ? Int64((seconds * 1000).rounded()) : 0
    }

    private func draw(at seconds: Double, frameSize: CGSize, storageSize: CGSize?) -> Rendered {
        let size = (width: Int32(frameSize.width.rounded()), height: Int32(frameSize.height.rounded()))
        guard size.width > 0, size.height > 0 else { return .frame(nil) }
        var isResized = false
        if size != self.frameSize {
            ass_set_frame_size(renderer, size.width, size.height)
            self.frameSize = size
            isResized = true
        }
        let storage = storageSize.map { (width: Int32($0.width.rounded()), height: Int32($0.height.rounded())) } ?? (0, 0)
        if storage != self.storageSize {
            ass_set_storage_size(renderer, storage.width, storage.height)
            self.storageSize = storage
            isResized = true
        }
        var change: Int32 = 0
        let images = ass_render_frame(renderer, track, Self.milliseconds(seconds), &change)
        guard change != 0 || isResized || !hasDrawn else { return .unchanged }
        hasDrawn = true
        return .frame(Self.pack(images, frameWidth: Int(size.width), frameHeight: Int(size.height)))
    }

    /// Coverage, a byte a pixel, `width` bytes a row, in whole pages of memory of its own, which Metal
    /// can read without copying it (`MTLDevice.makeBuffer(bytesNoCopy:length:options:deallocator:)`):
    /// pages from Swift's allocator, the simulator's Metal trapped on. Nil if there's no memory for it.
    final class Atlas: @unchecked Sendable {
        let width: Int
        let height: Int
        let bytes: UnsafeMutableRawPointer
        /// How many bytes `bytes` holds.
        let length: Int

        init?(width: Int, height: Int) {
            let page = Int(getpagesize())
            let length = max(1, (width * height + page - 1) / page) * page
            let bytes = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
            guard let bytes, bytes != MAP_FAILED else { return nil }
            self.width = width
            self.height = height
            self.bytes = bytes
            self.length = length
        }

        deinit {
            munmap(bytes, length)
        }

        /// The coverage at `x`, `y`.
        subscript(x: Int, y: Int) -> UInt8 {
            bytes.load(fromByteOffset: y * width + x, as: UInt8.self)
        }
    }

    /// The widest the atlas is, unless an image is wider: a 4K frame's width, so a line of dialogue fits
    /// on one row, and a song's syllables pack into a few.
    static let atlasWidth = 3840
    /// What the atlas's width is a multiple of, so Metal can read its rows in place: as wide as any GPU's
    /// alignment for a texture's rows in memory (`minimumLinearTextureAlignment(for:)`).
    static let atlasRowAlignment = 256

    /// libass's images as a frame: each one's coverage copied into rows of the atlas, left to right, a row
    /// as tall as its tallest, and where it goes, cut to the frame. Nil with nothing showing.
    static func pack(_ first: UnsafeMutablePointer<ASS_Image>?, frameWidth: Int, frameHeight: Int) -> Frame? {
        struct Placed {
            let image: ASS_Image
            let visible: (x: Int, y: Int, width: Int, height: Int)
            let atlasX: Int
            let atlasY: Int
        }
        var placed: [Placed] = []
        var widest = 0
        var next = first
        while let image = next?.pointee {
            next = image.next
            widest = max(widest, Int(image.w))
        }
        let atlasWidth = max(Self.atlasWidth, (widest + atlasRowAlignment - 1) / atlasRowAlignment * atlasRowAlignment)
        var cursor = (x: 0, y: 0, rowHeight: 0)
        next = first
        while let image = next?.pointee {
            next = image.next
            // RGBA, its alpha counting transparency.
            guard image.w > 0, image.h > 0, image.color & 0xFF < 0xFF, image.bitmap != nil else { continue }
            let left = max(0, Int(image.dst_x))
            let top = max(0, Int(image.dst_y))
            let right = min(frameWidth, Int(image.dst_x) + Int(image.w))
            let bottom = min(frameHeight, Int(image.dst_y) + Int(image.h))
            guard right > left, bottom > top else { continue }
            let width = right - left
            let height = bottom - top
            if cursor.x + width > atlasWidth {
                cursor = (0, cursor.y + cursor.rowHeight, 0)
            }
            placed.append(Placed(image: image, visible: (left, top, width, height), atlasX: cursor.x, atlasY: cursor.y))
            cursor.x += width
            cursor.rowHeight = max(cursor.rowHeight, height)
        }
        let atlasHeight = cursor.y + cursor.rowHeight
        guard !placed.isEmpty, atlasHeight > 0 else { return nil }
        guard let atlas = Atlas(width: atlasWidth, height: atlasHeight) else { return nil }
        for item in placed {
            guard let bitmap = item.image.bitmap else { continue }
            let stride = Int(item.image.stride)
            let fromX = item.visible.x - Int(item.image.dst_x)
            let fromY = item.visible.y - Int(item.image.dst_y)
            for row in 0..<item.visible.height {
                (atlas.bytes + (item.atlasY + row) * atlasWidth + item.atlasX)
                    .copyMemory(from: bitmap + (fromY + row) * stride + fromX, byteCount: item.visible.width)
            }
        }
        let images = placed.map { item in
            let color = item.image.color
            return Frame.Image(
                x: item.visible.x,
                y: item.visible.y,
                width: item.visible.width,
                height: item.visible.height,
                atlasX: item.atlasX,
                atlasY: item.atlasY,
                color: SIMD4(
                    Float(color >> 24) / 255,
                    Float((color >> 16) & 0xFF) / 255,
                    Float((color >> 8) & 0xFF) / 255,
                    Float(255 - (color & 0xFF)) / 255
                )
            )
        }
        return Frame(images: images, atlas: atlas)
    }
}
