import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  Heart, LoaderCircle, Pause, Play, Plus, Radio as RadioIcon, Search, Square, Trash2, X,
} from 'lucide-react';
import {
  browseRadio, searchRadio, RADIO_CATEGORIES,
  type RadioCategory, type RadioStation,
} from '../services/radioService';
import {
  addRadioCustom, clearRadioRecents, readRadioCustoms, readRadioFavourites,
  readRadioRecents, recordRadioRecent, removeRadioCustom, radioStationFromUrl, toggleRadioFavourite,
} from '../services/radioLibrary';
import {
  playRadioStation, readRadioState, setRadioVolume, stopRadio, subscribeRadio,
  toggleRadioPlay, type RadioPlaybackState,
} from '../services/radioPlayback';
import { useMusicPlayer } from './music/MusicPlayerProvider';
import './radio-view.css';

/**
 * Radio: VyseTV's radio section, rebuilt on PRAHA's surfaces.
 *
 * The browse rail is the reference's own thirteen categories, so the same
 * stations come back for the same tab. Favourites, recent and pasted streams
 * are the library's three lists; a station plays through `radioPlayback`, and
 * tuning one stops the music player so only one thing is ever playing.
 */
export default function RadioView() {
  const music = useMusicPlayer();
  const [category, setCategory] = useState<RadioCategory>('featured');
  const [stations, setStations] = useState<RadioStation[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [query, setQuery] = useState('');
  const [submitted, setSubmitted] = useState('');
  const [playback, setPlayback] = useState<RadioPlaybackState>(() => readRadioState());
  const [favourites, setFavourites] = useState<RadioStation[]>(() => readRadioFavourites());
  const [recents, setRecents] = useState<RadioStation[]>(() => readRadioRecents());
  const [customs, setCustoms] = useState<RadioStation[]>(() => readRadioCustoms());
  const [adding, setAdding] = useState(false);
  const [customUrl, setCustomUrl] = useState('');
  const [customName, setCustomName] = useState('');
  const [volume, setVolume] = useState(0.8);
  const requestRef = useRef(0);

  useEffect(() => subscribeRadio(setPlayback), []);

  const load = useCallback(async (next: RadioCategory, term: string) => {
    const tag = ++requestRef.current;
    setLoading(true);
    setError('');
    try {
      const items = term ? await searchRadio(term) : await browseRadio(next);
      if (tag !== requestRef.current) return;
      setStations(items);
      if (!items.length) setError('No station answered for this tab.');
    } catch (caught) {
      if (tag !== requestRef.current) return;
      setStations([]);
      setError(caught instanceof Error ? caught.message : 'The radio directory did not answer.');
    } finally {
      if (tag === requestRef.current) setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (category === 'favorites' || category === 'recents' || category === 'custom') return;
    void load(category, submitted);
  }, [category, submitted, load]);

  const shown = useMemo(() => {
    if (submitted) return stations;
    if (category === 'favorites') return favourites;
    if (category === 'recents') return recents;
    if (category === 'custom') return customs;
    return stations;
  }, [category, stations, favourites, recents, customs, submitted]);

  const tune = (station: RadioStation) => {
    // One thing plays at a time: the music player gives way to the station.
    if (music.currentTrack || music.isPlaying) music.clearPlayer();
    setRecents(recordRadioRecent(station));
    void playRadioStation(station);
  };

  const submit = (event: React.FormEvent) => {
    event.preventDefault();
    setSubmitted(query.trim());
  };

  const addCustom = (event: React.FormEvent) => {
    event.preventDefault();
    const station = radioStationFromUrl(customUrl, customName);
    if (!station) {
      setError('Paste a stream URL that starts with http:// or https://.');
      return;
    }
    setCustoms(addRadioCustom(station));
    setCustomUrl('');
    setCustomName('');
    setAdding(false);
    setCategory('custom');
    setSubmitted('');
  };

  const stationCard = (station: RadioStation) => {
    const tuned = playback.station?.id === station.id;
    const favourite = favourites.some((entry) => entry.id === station.id);
    return (
      <article key={station.id} className={`radio-card${tuned ? ' is-tuned' : ''}`}>
        <button type="button" className="radio-card-main" onClick={() => tune(station)} aria-label={`Play ${station.name}`}>
          <span className="radio-art">
            {station.logoUrl
              ? <img src={station.logoUrl} alt="" loading="lazy" />
              : <RadioIcon size={22} aria-hidden />}
            {tuned && playback.playing ? <span className="radio-live">LIVE</span> : null}
          </span>
          <span className="radio-meta">
            <strong>{station.name}</strong>
            <small>{station.genre || 'Internet radio'}</small>
            <small className="radio-facts">
              {[station.codec?.toUpperCase(), station.bitrate ? `${station.bitrate} kbps` : '', station.country].filter(Boolean).join(' · ')}
            </small>
          </span>
        </button>
        <button
          type="button"
          className={`radio-star${favourite ? ' is-on' : ''}`}
          onClick={() => setFavourites(toggleRadioFavourite(station))}
          aria-label={favourite ? `Remove ${station.name} from favourites` : `Add ${station.name} to favourites`}
        >
          <Heart size={15} aria-hidden />
        </button>
      </article>
    );
  };

  return (
    <section className="radio-view">
      <header className="radio-head">
        <div>
          <h2><RadioIcon size={18} aria-hidden /> Radio</h2>
          <p>Live stations from SomaFM and the Radio Browser directory.</p>
        </div>
        <form className="radio-search" onSubmit={submit}>
          <Search size={15} aria-hidden />
          <input
            type="search"
            value={query}
            placeholder="Search stations"
            onChange={(event) => setQuery(event.target.value)}
            aria-label="Search radio stations"
          />
          {submitted ? (
            <button type="button" onClick={() => { setSubmitted(''); setQuery(''); }} aria-label="Clear search">
              <X size={14} aria-hidden />
            </button>
          ) : null}
        </form>
      </header>

      <div className="radio-rail" role="tablist" aria-label="Radio categories">
        {RADIO_CATEGORIES.map((entry) => (
          <button
            key={entry.id}
            type="button"
            role="tab"
            aria-selected={!submitted && category === entry.id}
            className={`radio-chip${!submitted && category === entry.id ? ' is-active' : ''}`}
            onClick={() => { setSubmitted(''); setCategory(entry.id); }}
          >
            {entry.label}
          </button>
        ))}
      </div>

      {category === 'custom' && !submitted ? (
        <div className="radio-custom-bar">
          {adding ? (
            <form onSubmit={addCustom}>
              <input
                value={customUrl}
                onChange={(event) => setCustomUrl(event.target.value)}
                placeholder="https://stream.example/radio.mp3"
                aria-label="Stream URL"
                autoFocus
              />
              <input
                value={customName}
                onChange={(event) => setCustomName(event.target.value)}
                placeholder="Name (optional)"
                aria-label="Station name"
              />
              <button type="submit">Add</button>
              <button type="button" onClick={() => setAdding(false)}>Cancel</button>
            </form>
          ) : (
            <button type="button" className="radio-add" onClick={() => setAdding(true)}>
              <Plus size={15} aria-hidden /> Add a stream
            </button>
          )}
        </div>
      ) : null}

      {loading ? (
        <p className="radio-status"><LoaderCircle size={16} className="spin" aria-hidden /> Tuning the directory…</p>
      ) : null}
      {error && !loading ? <p className="radio-status is-error">{error}</p> : null}

      {!loading && shown.length ? (
        <div className="radio-grid">{shown.map(stationCard)}</div>
      ) : null}

      {!loading && !shown.length && !error ? (
        <p className="radio-status">
          {category === 'favorites' ? 'No favourites yet — the heart on a station keeps it here.'
            : category === 'recents' ? 'Nothing tuned yet.'
              : category === 'custom' ? 'No streams of your own yet.'
                : 'Nothing came back for this tab.'}
        </p>
      ) : null}

      {category === 'recents' && recents.length ? (
        <button type="button" className="radio-clear" onClick={() => { clearRadioRecents(); setRecents([]); }}>
          <Trash2 size={14} aria-hidden /> Clear recent
        </button>
      ) : null}

      {category === 'custom' && customs.length ? (
        <button
          type="button"
          className="radio-clear"
          onClick={() => { customs.forEach((station) => removeRadioCustom(station.id)); setCustoms([]); }}
        >
          <Trash2 size={14} aria-hidden /> Remove all
        </button>
      ) : null}

      {playback.station ? (
        <div className="radio-bar" role="region" aria-label="Radio player">
          <span className="radio-bar-art">
            {playback.station.logoUrl
              ? <img src={playback.station.logoUrl} alt="" />
              : <RadioIcon size={18} aria-hidden />}
          </span>
          <span className="radio-bar-meta">
            <strong>{playback.station.name}</strong>
            <small>{playback.error || playback.station.genre || 'Live'}</small>
          </span>
          <button type="button" onClick={toggleRadioPlay} aria-label={playback.playing ? 'Pause' : 'Play'}>
            {playback.loading
              ? <LoaderCircle size={18} className="spin" aria-hidden />
              : playback.playing ? <Pause size={18} aria-hidden /> : <Play size={18} aria-hidden />}
          </button>
          <input
            type="range"
            min={0}
            max={1}
            step={0.05}
            value={volume}
            aria-label="Radio volume"
            onChange={(event) => {
              const next = Number(event.target.value);
              setVolume(next);
              setRadioVolume(next);
            }}
          />
          <button type="button" onClick={stopRadio} aria-label="Stop radio">
            <Square size={16} aria-hidden />
          </button>
        </div>
      ) : null}
    </section>
  );
}
