import Foundation
import Combine

enum MusicSource: String, Codable, Equatable, CaseIterable {
    case appleMusic
    case spotify

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }
}

struct NowPlayingState: Equatable {
    let title: String
    let artist: String
    let album: String?
    let durationMs: Int?
    let positionMs: Int
    let isPlaying: Bool
    let source: MusicSource
    /// Spotify's track ID when the track is known from Spotify — lets the
    /// Spotify lyrics provider look up lyrics directly without a search.
    let spotifyTrackID: String?
    /// When `positionMs` was observed — the sync engine extrapolates from here.
    let capturedAt: Date

    init(
        title: String, artist: String, album: String?, durationMs: Int?, positionMs: Int,
        isPlaying: Bool, source: MusicSource, spotifyTrackID: String? = nil, capturedAt: Date
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.positionMs = positionMs
        self.isPlaying = isPlaying
        self.source = source
        self.spotifyTrackID = spotifyTrackID
        self.capturedAt = capturedAt
    }

    func with(isPlaying: Bool) -> NowPlayingState {
        NowPlayingState(
            title: title, artist: artist, album: album,
            durationMs: durationMs, positionMs: positionMs,
            isPlaying: isPlaying, source: source, spotifyTrackID: spotifyTrackID,
            capturedAt: capturedAt
        )
    }

    /// Same logical track (ignoring position/playback flags).
    func isSameTrack(as other: NowPlayingState) -> Bool {
        title == other.title && artist == other.artist && source == other.source
    }
}

protocol NowPlayingSource {
    var statePublisher: AnyPublisher<NowPlayingState?, Never> { get }
    func start()
    func stop()
}
