import React, { useEffect, useMemo, useState } from 'react';
import { createPortal } from 'react-dom';
import {
  Blocks, Check, Clapperboard, ExternalLink, Film, LoaderCircle, MessageSquare, Play, Plus, Sparkles, Star, Tv, Users, X,
} from 'lucide-react';
import { tmdbService } from '../services/tmdbService';
import { animeService, hasAnikuraId } from '../services/animeService';
import {
  MDBLIST_SOURCE_LABELS, fetchMdblistRatings, formatMdbListRating, type MdbListRating,
} from '../services/mdblist';
import type { LibraryStatus, MediaItem, TmdbEpisodeInfo, WatchProgress } from '../types';
import { Artwork, MediaCard } from './MediaCard';
import AnimeDiscussion from './AnimeDiscussion';
import MoctaleMeter from './MoctaleMeter';

const STATUS_OPTIONS: Array<{ value: LibraryStatus; label: string }> = [
  { value: 'watching', label: 'Watching' },
  { value: 'plan', label: 'Plan to Watch' },
  { value: 'hold', label: 'On Hold' },
  { value: 'completed', label: 'Completed' },
  { value: 'dropped', label: 'Dropped' },
];

const DetailsModal: React.FC<{
  item: MediaItem;
  tmdbEpisodesEnabled?: boolean;
  mdblistApiKey?: string;
  watchlist: MediaItem[];
  history: WatchProgress[];
  onClose: () => void;
  onPlay: (item: MediaItem, season?: number, episode?: number, episodeTitle?: string) => void;
  onEmbeddedPlayers: (item: MediaItem, season?: number, episode?: number) => void;
  onOpenPerson?: (personId: number, name: string) => void;
  onSelectRecommendation: (item: MediaItem) => void;
  onToggleWatchlist: (item: MediaItem, status?: LibraryStatus) => void;
  onUpdateStatus: (item: MediaItem, status: LibraryStatus) => void;
  inWatchlist: boolean;
}> = ({
  item,
  tmdbEpisodesEnabled = true,
  mdblistApiKey = '',
  watchlist,
  history,
  onClose,
  onPlay,
  onEmbeddedPlayers,
  onOpenPerson,
  onSelectRecommendation,
  onToggleWatchlist,
  onUpdateStatus,
  inWatchlist,
}) => {
  const [showTrailer, setShowTrailer] = useState(false);
  const [selectedSeason, setSelectedSeason] = useState(1);
  const [episodes, setEpisodes] = useState<TmdbEpisodeInfo[]>([]);
  const [animeEpisodes, setAnimeEpisodes] = useState<TmdbEpisodeInfo[]>([]);
  const [episodesLoading, setEpisodesLoading] = useState(false);
  // Per-episode IMDb ratings (Cinemeta fills gaps in TMDB episode ratings).
  const [imdbRatings, setImdbRatings] = useState<Record<number, number>>({});
  // Multi-source ratings from MDBList (Trakt, RT, Metacritic, Letterboxd, MAL).
  const [mdblistRatings, setMdblistRatings] = useState<MdbListRating[]>([]);
  // Section manager (port of Nuvio's MetaScreenSettingsRepository): hide
  // sections per user preference, persisted.
  const [hiddenSections, setHiddenSections] = useState<string[]>(() => {
    try {
      const raw = localStorage.getItem('praha.details.sections.v1');
      return raw ? (JSON.parse(raw) as string[]) : [];
    } catch {
      return [];
    }
  });
  const toggleSection = (sectionId: string) => {
    setHiddenSections((current) => {
      const next = current.includes(sectionId) ? current.filter((entry) => entry !== sectionId) : [...current, sectionId];
      try { localStorage.setItem('praha.details.sections.v1', JSON.stringify(next)); } catch { /* best effort */ }
      return next;
    });
  };
  // Addon-catalog items carry no TMDB id; enrich once so the episode list is
  // always TMDB-backed for series (user request), with the addon manifest
  // left to do what it does best: streams.
  const [enriched, setEnriched] = useState<MediaItem | null>(null);
  const [discussionEpisode, setDiscussionEpisode] = useState<number | undefined>();
  const discussionRef = React.useRef<HTMLDivElement | null>(null);

  const baseItem = enriched || item;

  const animeSlug = item.anime?.slug || (item.source === 'anicore' ? item.id.slice('anicore:'.length) : '');
  const isAnime = Boolean(animeSlug);

  const savedEntry = useMemo(
    () => watchlist.find((entry) => entry.id === item.id),
    [watchlist, item.id],
  );

  const savedProgress = useMemo(
    () => history.find((entry) => entry.media.id === item.id),
    [history, item.id],
  );

  useEffect(() => {
    setShowTrailer(false);
    setEnriched(null);
    if (savedProgress?.season) setSelectedSeason(savedProgress.season);
    else if (item.seasons?.length) setSelectedSeason(item.seasons[0].seasonNumber);
    else setSelectedSeason(1);
  }, [item.id, savedProgress?.season, item.seasons]);

  // Enrich once so Seasons & Episodes, Cast, Networks, Show Details and More
  // like this always render — for every source (TMDB home items are usually
  // enriched upstream; addon/catalog items are not).
  useEffect(() => {
    if (animeSlug || enriched) return;
    const missing = !item.cast?.length
      || !item.recommendations?.length
      || (item.type === 'series' && !item.tmdbId)
      || (item.type === 'series' && !item.seasons?.length);
    if (!missing) return;
    let active = true;
    tmdbService.enrich(item)
      .then((full) => {
        if (!active) return;
        if (full.tmdbId) setEnriched(full);
      })
      .catch(() => undefined);
    return () => { active = false; };
  }, [item, animeSlug, enriched]);

  // Anime episode guides come from AniCore (season-aware) instead of TMDB.
  useEffect(() => {
    if (item.type !== 'series' || !animeSlug) {
      setAnimeEpisodes([]);
      return;
    }
    let active = true;
    setEpisodesLoading(true);
    animeService.getEpisodes(animeSlug)
      .then((list) => {
        if (!active) return;
        setAnimeEpisodes(list);
        if (list.length) {
          const seasons = [...new Set(list.map((episode) => episode.season))].sort((a, b) => a - b);
          setSelectedSeason((current) => (seasons.includes(current) ? current : seasons[0]));
        }
      })
      .catch(() => { if (active) setAnimeEpisodes([]); })
      .finally(() => { if (active) setEpisodesLoading(false); });
    return () => { active = false; };
  }, [animeSlug, item.id, item.type]);

  useEffect(() => {
    // A metadata addon's own episode list wins over TMDB's: the ids it carries
    // are what the stream addons are asked by, and an addon that counts
    // episodes its own way (Kitsu) would be asked for the wrong one.
    const addonVideos = baseItem.addonVideos;
    if (addonVideos?.length) {
      const list = addonVideos
        .filter((video) => video.season === selectedSeason)
        .map((video): TmdbEpisodeInfo => ({
          id: video.tmdbId ?? video.season * 10000 + video.episode,
          season: video.season,
          episode: video.episode,
          title: video.name,
          overview: video.overview,
          still: video.thumbnail,
          airDate: video.released,
          runtime: video.runtime,
        }));
      setEpisodes(list);
      setEpisodesLoading(false);
      return;
    }
    if (!tmdbEpisodesEnabled || item.type !== 'series' || !baseItem.tmdbId || animeSlug) {
      setEpisodes([]);
      return;
    }
    let active = true;
    setEpisodesLoading(true);
    tmdbService.getSeason(baseItem.tmdbId, selectedSeason)
      .then((list) => { if (active) setEpisodes(list); })
      .catch(() => { if (active) setEpisodes([]); })
      .finally(() => { if (active) setEpisodesLoading(false); });
    return () => { active = false; };
  }, [item.id, item.type, baseItem.tmdbId, baseItem.addonVideos, selectedSeason, animeSlug, tmdbEpisodesEnabled]);

  // MDBList only addresses titles by IMDb id; without a key or an id it stays empty.
  useEffect(() => {
    let active = true;
    setMdblistRatings([]);
    const imdbId = baseItem.imdbId || item.imdbId;
    if (!mdblistApiKey.trim() || !imdbId) return () => { active = false; };
    void fetchMdblistRatings(
      mdblistApiKey,
      baseItem.type === 'movie' ? 'movie' : 'show',
      imdbId,
    ).then((ratings) => {
      if (active) setMdblistRatings(ratings);
    });
    return () => { active = false; };
  }, [mdblistApiKey, baseItem.imdbId, baseItem.type, item.imdbId]);

  // Cinemeta carries per-episode IMDb ratings — merge any TMDB missed.
  useEffect(() => {
    if (item.type !== 'series' || !item.imdbId || animeSlug) return;
    let active = true;
    fetch(`https://v3-cinemeta.strem.io/series/${encodeURIComponent(item.imdbId)}.json`)
      .then((response) => (response.ok ? response.json() : null))
      .then((data: { meta?: { videos?: Array<{ season?: number; episode?: number; imdbRating?: string | number }> } } | null) => {
        if (!active || !data?.meta?.videos) return;
        const ratings: Record<number, number> = {};
        for (const video of data.meta.videos) {
          if (video.season !== selectedSeason || video.imdbRating === undefined) continue;
          const rating = Number(video.imdbRating);
          if (Number.isFinite(rating) && rating > 0) ratings[video.episode || 0] = rating;
        }
        setImdbRatings(ratings);
      })
      .catch(() => undefined);
    return () => { active = false; };
  }, [item.id, item.type, item.imdbId, selectedSeason, animeSlug]);

  useEffect(() => {
    const handler = (event: KeyboardEvent) => event.key === 'Escape' && onClose();
    window.addEventListener('keydown', handler);
    document.body.classList.add('modal-open');
    return () => { window.removeEventListener('keydown', handler); document.body.classList.remove('modal-open'); };
  }, [onClose]);

  const seasonNumbers = useMemo(() => {
    if (animeEpisodes.length) {
      const counts = new Map<number, number>();
      animeEpisodes.forEach((episode) => counts.set(episode.season, (counts.get(episode.season) || 0) + 1));
      return [...counts.entries()].sort((a, b) => a[0] - b[0]).map(([seasonNumber, episodeCount]) => ({
        id: seasonNumber,
        seasonNumber,
        name: `Season ${seasonNumber}`,
        episodeCount,
      }));
    }
    if (baseItem.seasons?.length) return baseItem.seasons;
    const total = baseItem.numberOfSeasons || (item.type === 'series' ? 1 : 0);
    return Array.from({ length: total }, (_, idx) => ({
      id: idx + 1,
      seasonNumber: idx + 1,
      name: `Season ${idx + 1}`,
      episodeCount: 0,
    }));
  }, [baseItem.seasons, baseItem.numberOfSeasons, item.type, animeEpisodes]);

  const visibleEpisodes = useMemo(
    () => (animeEpisodes.length ? animeEpisodes.filter((episode) => episode.season === selectedSeason) : episodes),
    [animeEpisodes, episodes, selectedSeason],
  );

  const modal = (
    <div className="modal-backdrop details-modal-shell" onMouseDown={(event) => event.target === event.currentTarget && onClose()}>
      <section className="details-modal details-modal-rich" role="dialog" aria-modal="true" aria-label={item.title}>
        <button className="modal-close floating" onClick={onClose} aria-label="Close details"><X size={20} /></button>

        <div className="details-backdrop">
          {showTrailer && item.trailerKey ? (
            <iframe
              className="details-trailer-frame"
              src={`https://www.youtube.com/embed/${item.trailerKey}?autoplay=1&rel=0`}
              title={item.trailerName || `${item.title} trailer`}
              allow="autoplay; encrypted-media; picture-in-picture"
              allowFullScreen
            />
          ) : (
            <Artwork src={item.backdrop || item.poster} alt="" />
          )}
          <div />
        </div>

        <div className="details-body">
          <div className="details-poster"><Artwork src={item.poster} alt={item.title} /></div>
          <div className="details-copy">
            <span className="details-kicker">
              {item.source === 'stremio'
                ? 'FROM YOUR ADDON'
                : item.source === 'anicore'
                  ? 'FROM THE ANIME INDEX'
                  : item.source === 'imdx'
                    ? 'FROM IMDX'
                    : item.source === 'youtube'
                      ? 'FROM YOUTUBE · FLOW'
                      : item.source === 'cloudstream'
                        ? 'FROM A CLOUDSTREAM EXTENSION'
                        : item.type === 'movie' ? 'FEATURE FILM' : 'SERIES'}
            </span>
            <h2>{item.title}</h2>
            <div className="details-meta">
              {item.rating && <span className="hero-rating"><Star size={13} fill="currentColor" />{item.rating.toFixed(1)}</span>}
              {mdblistRatings.map((rating) => (
                <span
                  key={rating.source}
                  className="details-ext-rating"
                  title={`${MDBLIST_SOURCE_LABELS[rating.source]} rating${rating.certified ? ' · certified' : ''}`}
                >
                  <b>{MDBLIST_SOURCE_LABELS[rating.source]}</b>{formatMdbListRating(rating)}
                  {rating.certified ? <span aria-hidden="true">✓</span> : null}
                </span>
              ))}
              <span>{item.year || '—'}</span>
              {item.runtime && <><i /><span>{item.runtime}</span></>}
              {item.maturity && <span className="maturity-badge">{item.maturity}</span>}
              {item.director && <span className="details-director">By {item.director}</span>}
            </div>

            {item.genres.length > 0 && (
              <div className="genre-list">{item.genres.map((genre) => <span key={genre}>{genre}</span>)}</div>
            )}

            {item.anime && (
              <div className="anime-detail-strip">
                <span className="anime-detail-badge"><Sparkles size={12} /> {item.anime.format || 'Anime'}</span>
                {item.anime.status && <span>{item.anime.status}</span>}
                {item.anime.episodeCount ? <span>{item.anime.episodeCount} episodes</span> : null}
                {item.anime.malId ? <span>MAL {item.anime.malId}</span> : null}
                {item.anime.anilistId ? <span>AniList {item.anime.anilistId}</span> : null}
                {item.imdbId ? <span>{item.imdbId}</span> : null}
              </div>
            )}

            {item.source !== 'youtube' && item.source !== 'iptv' && (
              <MoctaleMeter title={item.title} year={item.year || baseItem.year || item.anime?.seasonYear?.toString()}
                type={isAnime || item.addonType === 'anime' ? 'anime' : item.type} />
            )}

            <p className="details-overview">{item.overview || 'No description is available for this title yet.'}</p>

            <div className="details-actions">
              <button
                className="button button-primary"
                onClick={() => onPlay(
                  item,
                  item.type === 'series' ? (savedProgress?.season || selectedSeason) : undefined,
                  item.type === 'series' ? (savedProgress?.episode || 1) : undefined,
                  savedProgress?.episodeTitle,
                )}
              >
                <Play size={18} fill="currentColor" />
                {savedProgress && savedProgress.progress > 2
                  ? (item.type === 'series'
                    ? `Resume S${savedProgress.season || 1} E${savedProgress.episode || 1}`
                    : `Resume (${Math.round(savedProgress.progress)}%)`)
                  : 'Find sources'}
              </button>

              <button className="button button-secondary" onClick={() => onEmbeddedPlayers(item, item.type === 'series' ? selectedSeason : undefined, item.type === 'series' ? (savedProgress?.season === selectedSeason ? savedProgress.episode || 1 : 1) : undefined)}><ExternalLink size={18} /> Embedded players</button>

              {item.trailerKey && (
                <button className="button button-secondary" onClick={() => setShowTrailer((prev) => !prev)}>
                  <Clapperboard size={18} /> {showTrailer ? 'Hide trailer' : 'Watch trailer'}
                </button>
              )}

              <button
                className={`button button-secondary ${inWatchlist ? 'is-saved' : ''}`}
                onClick={() => onToggleWatchlist(item, 'plan')}
              >
                {inWatchlist ? <Check size={18} /> : <Plus size={18} />}
                {inWatchlist ? 'In library' : 'Add to library'}
              </button>

              <select
                className="details-status-select"
                aria-label="Library status"
                value={savedEntry?.libraryStatus || (inWatchlist ? 'watching' : '')}
                onChange={(event) => {
                  const next = event.target.value as LibraryStatus;
                  if (next) onUpdateStatus(item, next);
                }}
              >
                <option value="" disabled>List status…</option>
                {STATUS_OPTIONS.map((opt) => (
                  <option key={opt.value} value={opt.value}>{opt.label}</option>
                ))}
              </select>
            </div>

            <div className="details-source-note">
              <Blocks size={15} />
              <span>Streams & subtitles are fetched live from your Stremio addons and Nuvio plugins.</span>
            </div>
            {isAnime && (
              <div className="details-source-note">
                <Sparkles size={15} />
                <span>Metadata &amp; episodes from AniCore; anything Anikura carries is credited in the discussion below.</span>
              </div>
            )}
          </div>
        </div>

        {!hiddenSections.includes('episodes') && item.type === 'series' && (baseItem.tmdbId || animeSlug) && seasonNumbers.length > 0 && (
          <section className="details-section">
            <div className="details-section-head">
              <h3><Tv size={17} /> Seasons & Episodes</h3>
              <div className="season-tabs">
                {seasonNumbers.map((season) => (
                  <button
                    key={season.seasonNumber}
                    className={selectedSeason === season.seasonNumber ? 'active' : ''}
                    onClick={() => setSelectedSeason(season.seasonNumber)}
                  >
                    {season.name}{season.episodeCount ? ` (${season.episodeCount})` : ''}
                  </button>
                ))}
              </div>
            </div>

            {episodesLoading ? (
              <div className="details-episodes-loading">
                <LoaderCircle size={18} className="spin" /> Loading Season {selectedSeason} episodes…
              </div>
            ) : visibleEpisodes.length > 0 ? (
              <div className="details-episode-list">
                {visibleEpisodes.map((ep) => {
                  const epHistory = history.find(
                    (h) => h.media.id === item.id && h.season === selectedSeason && h.episode === ep.episode,
                  );
                  return (
                    <article key={ep.id} className="details-episode-card">
                      <button
                        className="details-episode-thumb"
                        onClick={() => onPlay(item, selectedSeason, ep.episode, ep.title)}
                        aria-label={`Play S${selectedSeason} E${ep.episode} ${ep.title}`}
                      >
                        <Artwork src={ep.still || item.backdrop || item.poster} alt={ep.title} />
                        <span className="ep-play-badge"><Play size={15} fill="currentColor" /></span>
                        {epHistory && (
                          <span className="ep-progress"><i style={{ width: `${Math.min(100, epHistory.progress)}%` }} /></span>
                        )}
                      </button>
                      <div className="details-episode-info">
                        <div className="details-episode-top">
                          <strong>{ep.episode}. {ep.title}</strong>
                          <span>
                            {ep.runtime ? `${ep.runtime}m` : ''}
                            {ep.airDate ? ` · ${ep.airDate}` : ''}
                            {ep.rating ? ` · ★ ${ep.rating}` : (!ep.rating && imdbRatings[ep.episode] ? ` · ★ ${imdbRatings[ep.episode].toFixed(1)}` : '')}
                          </span>
                        </div>
                        <p>{ep.overview || 'Tap to search available sources for this episode.'}</p>
                        <button
                          className="text-button episode-comments-button"
                          onClick={() => {
                            setDiscussionEpisode(ep.episode);
                            window.setTimeout(() => discussionRef.current?.scrollIntoView?.({ behavior: 'smooth', block: 'center' }), 60);
                          }}
                        >
                          <MessageSquare size={12} /> Episode discussion
                        </button>
                      </div>
                      <button
                        className="button button-small button-secondary"
                        onClick={() => onPlay(item, selectedSeason, ep.episode, ep.title)}
                      >
                        <Play size={13} fill="currentColor" /> Play
                      </button>
                    </article>
                  );
                })}
              </div>
            ) : null}
          </section>
        )}

        {(item.type === 'series' || isAnime) && (isAnime || hasAnikuraId(item)) && (
          <div ref={discussionRef}>
            {!hiddenSections.includes('discussion') && <AnimeDiscussion item={item} initialEpisode={discussionEpisode || 1} compact />}
          </div>
        )}

        {(baseItem.networks?.length || baseItem.status || baseItem.originCountry || baseItem.originalLanguage || baseItem.maturity || baseItem.runtime) && (
          <section className="details-section">
            <div className="details-section-head">
              <h3><Sparkles size={17} /> Show details</h3>
            </div>
            <div className="details-meta-table">
              {baseItem.status && (
                <div className="details-meta-row"><span>Status</span><strong>{baseItem.status}</strong></div>
              )}
              {item.year && (
                <div className="details-meta-row"><span>Release info</span><strong>{item.year}</strong></div>
              )}
              {baseItem.runtime && (
                <div className="details-meta-row"><span>Runtime</span><strong>{baseItem.runtime}</strong></div>
              )}
              {baseItem.maturity && (
                <div className="details-meta-row"><span>Certification</span><strong>{baseItem.maturity}</strong></div>
              )}
              {baseItem.originCountry && (
                <div className="details-meta-row"><span>Origin country</span><strong>{baseItem.originCountry}</strong></div>
              )}
              {baseItem.originalLanguage && (
                <div className="details-meta-row"><span>Original language</span><strong>{baseItem.originalLanguage}</strong></div>
              )}
            </div>
            {baseItem.networks && baseItem.networks.length > 0 && (
              <>
                <h3 style={{ margin: '14px 0 8px', fontSize: '15px', color: 'var(--text)' }}>Networks</h3>
                <div className="details-network-row">
                  {baseItem.networks.map((network) => (
                    <span className="network-chip" key={network}>{network}</span>
                  ))}
                </div>
              </>
            )}
          </section>
        )}

        <div className="details-section-manager" aria-label="Show or hide sections">
          <span>Sections:</span>
          {([['episodes', 'Episodes'], ['cast', 'Cast'], ['recs', 'More like this'], ['discussion', 'Comments']] as const).map(([id, label]) => (
            <button
              key={id}
              className={!hiddenSections.includes(id) ? 'active' : ''}
              onClick={() => toggleSection(id)}
            >
              {label}
            </button>
          ))}
        </div>

        {item.cast && item.cast.length > 0 && !hiddenSections.includes('cast') && (
          <section className="details-section">
            <div className="details-section-head">
              <h3><Users size={17} /> Cast</h3>
            </div>
            <div className="details-cast-row">
              {item.cast.map((actor) => (
                <div
                  className="cast-chip cast-chip-clickable"
                  key={actor.id}
                  onClick={() => onOpenPerson?.(actor.id, actor.name)}
                  role={onOpenPerson ? 'button' : undefined}
                  title={onOpenPerson ? `Open ${actor.name}` : undefined}
                  style={onOpenPerson ? { cursor: 'pointer' } : undefined}
                >
                  <div className="cast-avatar"><Artwork src={actor.profile} alt={actor.name} /></div>
                  <div>
                    <strong>{actor.name}</strong>
                    {actor.character && <span>{actor.character}</span>}
                  </div>
                </div>
              ))}
            </div>
          </section>
        )}

        {!hiddenSections.includes('recs') && baseItem.recommendations && baseItem.recommendations.length > 0 && (
          <section className="details-section">
            <div className="details-section-head">
              <h3><Film size={17} /> More like this</h3>
            </div>
            <div className="details-rec-grid">
              {baseItem.recommendations.slice(0, 6).map((rec) => (
                <MediaCard
                  key={rec.id}
                  item={rec}
                  onSelect={onSelectRecommendation}
                  onToggleWatchlist={onToggleWatchlist}
                  inWatchlist={watchlist.some((w) => w.id === rec.id)}
                  compact
                />
              ))}
            </div>
          </section>
        )}
      </section>
    </div>
  );
  return typeof document === 'undefined' ? modal : createPortal(modal, document.body);
};

export default DetailsModal;
