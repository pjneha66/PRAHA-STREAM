import React, { useEffect, useRef, useState } from 'react';
import {
  ArrowDown, ArrowUp, ArrowUpRight, Blocks, Boxes, Braces, Check, ChevronDown, ChevronUp, CircleAlert,
  Cloud, Compass, ExternalLink, Layers, Package, PackageOpen, Play, Plug, RefreshCw,
  Search, Settings2, ShieldCheck, Sliders, Sparkles, Trash2, WandSparkles, X, Zap, Pencil,
} from 'lucide-react';
import EcosystemsPanel from './EcosystemsPanel';
import HikariExtensionsPanel from './HikariExtensionsPanel';
import RuleScraperPanel from './RuleScraperPanel';
import type { MediaItem } from '../types';
import { CURATED_EXTENSIONS, type CuratedExtensionItem } from '../data/extensionCatalog';
import {
  fetchStremioAddonCatalogs, fetchStremioManifest, getAddonConfigureUrl,
  type DiscoveredStremioAddon,
} from '../services/stremioService';
import {
  fetchNuvioRepository, getNuvioScraperSettingsSchema, testNuvioScraper,
} from '../services/nuvioService';
import { cloudStreamAvailable } from '../services/cloudstreamService';
import {
  describeInstalledRepository, installPluginRepository, refreshPluginRepository, setPluginEnabled,
} from '../services/pluginRepositories';
import { browsePlugins, setPluginBrowse } from '../services/pluginCatalogs';
import { sameRepository } from '../services/pluginIndex';
import PluginBrowser from './PluginBrowser';
import { allowsAdult } from '../services/nsfwGate';
import type {
  AppSettings, InstalledAddon, NuvioRepository, NuvioScraper, NuvioSettingField, PluginRepository, UserProfile,
} from '../types';
import { Toggle } from './SettingsView';

interface ExtensionsProps {
  addons: InstalledAddon[];
  repositories: NuvioRepository[];
  pluginRepositories: PluginRepository[];
  nuvioSettings: Record<string, Record<string, unknown>>;
  /** The saved settings and active profile, for the adult-content gate. */
  settings: AppSettings;
  profile?: UserProfile | null;
  setAddons: (updater: InstalledAddon[] | ((current: InstalledAddon[]) => InstalledAddon[])) => void;
  setRepositories: (updater: NuvioRepository[] | ((current: NuvioRepository[]) => NuvioRepository[])) => void;
  setPluginRepositories: (updater: PluginRepository[] | ((current: PluginRepository[]) => PluginRepository[])) => void;
  setNuvioSettings: (updater: Record<string, Record<string, unknown>> | ((current: Record<string, Record<string, unknown>>) => Record<string, Record<string, unknown>>)) => void;
  notify: (message: string, tone?: 'default' | 'success' | 'error') => void;
  /** CloudStream extensions are managed natively; this opens that screen. */
  onOpenCloudStream: () => void;
  onOpenHikari?: (item: MediaItem) => void;
  onOpenRuleScraper?: (item: MediaItem) => void;
}

const resourceNames = (addon: InstalledAddon) => [...new Set(addon.manifest.resources.map((resource) => resource.name))];
const shortUrl = (url: string) => { try { return new URL(url).hostname; } catch { return url; } };

function moveItem<T>(list: T[], index: number, direction: -1 | 1): T[] {
  const nextIndex = index + direction;
  if (nextIndex < 0 || nextIndex >= list.length) return list;
  const copy = [...list];
  const [picked] = copy.splice(index, 1);
  copy.splice(nextIndex, 0, picked);
  return copy;
}

const AddonLogo: React.FC<{ src?: string }> = ({ src }) => {
  const [failed, setFailed] = useState(false);
  if (!src || failed) return <Blocks size={24} />;
  return <img src={src} alt="" onError={() => setFailed(true)} />;
};

const ExtensionsView: React.FC<ExtensionsProps> = ({
  addons, repositories, pluginRepositories, nuvioSettings, settings, profile,
  setAddons, setRepositories, setPluginRepositories, setNuvioSettings, notify, onOpenCloudStream, onOpenHikari, onOpenRuleScraper,
}) => {
  const [tab, setTab] = useState<'stremio' | 'nuvio' | 'jsplugins' | 'cloudstream' | 'directory' | 'ecosystems' | 'hikari' | 'rulescraper'>('stremio');
  const [installUrl, setInstallUrl] = useState('');
  const [installing, setInstalling] = useState(false);
  const [installError, setInstallError] = useState('');
  const [busy, setBusy] = useState('');
  const [expanded, setExpanded] = useState<string | null>(null);
  const [catalogAddons, setCatalogAddons] = useState<DiscoveredStremioAddon[]>([]);
  const [editingScraper, setEditingScraper] = useState<NuvioScraper | null>(null);
  const [scraperSchema, setScraperSchema] = useState<NuvioSettingField[]>([]);
  const [scraperDraft, setScraperDraft] = useState<Record<string, unknown>>({});
  const [schemaLoading, setSchemaLoading] = useState(false);
  /** A "Find plugins" card whose install failed, so its own card can say why. */
  const [browserFailure, setBrowserFailure] = useState<{ url: string; message: string } | null>(null);
  /** Switching scrapers while a schema loads must not show the old one's fields. */
  const schemaRequestRef = useRef(0);

  const activeAddons = addons.filter((addon) => addon.enabled).length;
  const activeRepos = repositories.filter((repo) => repo.enabled).length;
  const catalogs = addons.filter((addon) => addon.enabled).reduce((sum, addon) => sum + addon.manifest.catalogs.length, 0);
  const providers = repositories.reduce((sum, repo) => sum + repo.scrapers.length, 0);
  const activePlugins = pluginRepositories.filter((repo) => repo.enabled)
    .reduce((sum, repo) => sum + repo.plugins.filter((plugin) => plugin.enabled).length, 0);

  useEffect(() => {
    if (tab !== 'directory') return;
    let active = true;
    fetchStremioAddonCatalogs(addons)
      .then((list) => { if (active) setCatalogAddons(list); })
      .catch(() => { if (active) setCatalogAddons([]); });
    return () => { active = false; };
  }, [tab, addons]);

  const installFromUrl = async (targetUrl: string, kind: 'stremio' | 'nuvio' | 'jsplugins') => {
    setInstalling(true); setInstallError(''); setBusy(targetUrl);
    if (kind === 'jsplugins') setBrowserFailure(null);
    try {
      if (kind === 'jsplugins') {
        const installed = await installPluginRepository(targetUrl);
        const installedKey = sameRepository(installed.url);
        if (pluginRepositories.some((repo) => sameRepository(repo.url) === installedKey)) {
          throw new Error('That plugin repository is already installed.');
        }
        // A Vega repository's providers are read now, so its lists can be
        // browsed straight away (VyseTV reads them at install too).
        const described = await describeInstalledRepository(installed);
        setPluginRepositories((current) => current.some((repo) => sameRepository(repo.url) === installedKey) ? current : [...current, described]);
        setInstallUrl((current) => current.trim() === targetUrl.trim() ? '' : current);
        notify(`${described.name} installed — ${described.plugins.length} plugin${described.plugins.length === 1 ? '' : 's'}.`, 'success');
        return;
      }
      if (kind === 'stremio') {
        const installed = await fetchStremioManifest(targetUrl);
        if (addons.some((addon) => addon.manifestUrl === installed.manifestUrl || addon.manifest.id === installed.manifest.id)) {
          throw new Error('That addon is already installed.');
        }
        setAddons((current) => [...current, installed]);
        notify(`${installed.manifest.name} is ready to use.`, 'success');
      } else {
        const installed = await fetchNuvioRepository(targetUrl);
        if (repositories.some((repo) => repo.manifestUrl === installed.manifestUrl)) {
          throw new Error('That repository is already installed.');
        }
        setRepositories((current) => [...current, installed]);
        notify(`${installed.name} added with ${installed.scrapers.length} provider${installed.scrapers.length === 1 ? '' : 's'}.`, 'success');
      }
      setInstallUrl((current) => current.trim() === targetUrl.trim() ? '' : current);
    } catch (error) {
      const message = error instanceof TypeError && error.message === 'Failed to fetch'
        ? 'The source could not be reached. Check the URL and network connection.'
        : error instanceof Error ? error.message : 'Installation failed.';
      setInstallError(message);
      // The browser's cards have no URL field above them, so a failure there is
      // reported on the card itself (as upstream's `_failed` does).
      if (kind === 'jsplugins') setBrowserFailure({ url: targetUrl, message });
      notify(message, 'error');
    } finally {
      setInstalling(false);
      setBusy('');
    }
  };

  const install = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!installUrl.trim()) { setInstallError('Enter a repository or manifest URL.'); return; }
    if (tab === 'stremio' || tab === 'nuvio' || tab === 'jsplugins') await installFromUrl(installUrl, tab);
  };

  const refreshPluginRepo = async (repo: PluginRepository) => {
    setBusy(repo.url);
    try {
      const refreshed = await refreshPluginRepository(repo);
      setPluginRepositories((current) => current.map((entry) => entry.url === repo.url ? refreshed : entry));
      notify(`${refreshed.name} is up to date — ${refreshed.plugins.length} plugin${refreshed.plugins.length === 1 ? '' : 's'}.`, 'success');
      // Read the new providers' lists in the background: the repository is
      // usable now either way, and a large one would keep the user waiting.
      void describeInstalledRepository(refreshed)
        .then((described) => setPluginRepositories((current) => current.map((entry) => entry.url === repo.url ? described : entry)))
        .catch(() => undefined);
    } catch (error) { notify(error instanceof Error ? error.message : 'Could not refresh plugin repository.', 'error'); }
    finally { setBusy(''); }
  };

  const refreshAddon = async (addon: InstalledAddon) => {
    setBusy(addon.manifestUrl);
    try {
      const refreshed = await fetchStremioManifest(addon.manifestUrl);
      // The manifest is the source's own data; the user's local choices
      // (rename, feature switches, enabled state) survive a refresh.
      setAddons((current) => current.map((entry) => entry.manifestUrl === addon.manifestUrl
        ? { ...refreshed, enabled: entry.enabled, installedAt: entry.installedAt, renamedTitle: entry.renamedTitle, features: entry.features }
        : entry));
      notify(`${addon.manifest.name} is up to date.`, 'success');
    } catch (error) { notify(error instanceof Error ? error.message : 'Could not refresh addon.', 'error'); }
    finally { setBusy(''); }
  };

  const refreshRepository = async (repository: NuvioRepository) => {
    setBusy(repository.manifestUrl);
    try {
      const refreshed = await fetchNuvioRepository(repository.manifestUrl, repository);
      setRepositories((current) => current.map((entry) => entry.manifestUrl === repository.manifestUrl ? refreshed : entry));
      notify(`${repository.name} is up to date.`, 'success');
    } catch (error) { notify(error instanceof Error ? error.message : 'Could not refresh repository.', 'error'); }
    finally { setBusy(''); }
  };

  const testScraper = async (scraper: NuvioScraper, repositoryName: string) => {
    setBusy(scraper.id);
    try {
      const results = await testNuvioScraper(scraper, repositoryName, nuvioSettings[scraper.id] || {});
      notify(results.length ? `${scraper.name} returned ${results.length} test stream${results.length === 1 ? '' : 's'}.` : `${scraper.name} ran successfully but returned no test streams.`, 'success');
    } catch (error) { notify(`${scraper.name}: ${error instanceof Error ? error.message : 'Test failed.'}`, 'error'); }
    finally { setBusy(''); }
  };

  const openScraperSettings = async (scraper: NuvioScraper) => {
    const request = ++schemaRequestRef.current;
    setEditingScraper(scraper);
    const existing = nuvioSettings[scraper.id] || {};
    setScraperDraft({ ...existing });
    setScraperSchema([]);
    setSchemaLoading(true);
    try {
      const schema = await getNuvioScraperSettingsSchema(scraper, existing);
      if (request !== schemaRequestRef.current) return;
      setScraperSchema(schema);
      const merged: Record<string, unknown> = { ...existing };
      schema.forEach((field) => {
        if (merged[field.key] === undefined && field.defaultValue !== undefined) {
          merged[field.key] = field.defaultValue;
        }
      });
      setScraperDraft(merged);
    } catch {
      if (request === schemaRequestRef.current) setScraperSchema([]);
    } finally {
      if (request === schemaRequestRef.current) setSchemaLoading(false);
    }
  };

  const saveScraperSettings = () => {
    if (!editingScraper) return;
    setNuvioSettings((current) => ({ ...current, [editingScraper.id]: scraperDraft }));
    notify(`Saved settings for ${editingScraper.name}.`, 'success');
    setEditingScraper(null);
  };

  const isCuratedInstalled = (item: CuratedExtensionItem) =>
    addons.some((addon) => addon.manifestUrl.toLowerCase() === item.manifestUrl.toLowerCase());

  return (
    <div className="standard-page extensions-page page-enter">
      <div className="extension-hero">
        <div className="extension-orbit orbit-one" /><div className="extension-orbit orbit-two" />
        <span className="extension-hero-icon"><WandSparkles size={26} /></span>
        <div><span className="page-kicker">POWERED BY YOUR SOURCES</span><h1>Make PRAHA your own.</h1><p>Connect Stremio addons and Nuvio scrapers with native Android CORS bypass and priority ordering.</p></div>
        <div className="compatibility-badges"><span><Blocks size={16} /> Stremio + Subtitles</span><span><Zap size={16} /> Nuvio compatible</span></div>
      </div>

      <div className="extension-stats">
        <div><span className="stat-icon lime"><Plug size={19} /></span><p>Active sources<strong>{activeAddons + activeRepos}</strong></p><small>Ready when you are</small></div>
        <div><span className="stat-icon blue"><Zap size={19} /></span><p>Nuvio providers<strong>{providers}</strong></p><small>Individual scrapers</small></div>
        <div><span className="stat-icon violet"><Layers size={19} /></span><p>Available catalogs<strong>{catalogs}</strong></p><small>Across installed addons</small></div>
      </div>

      <div className="extension-tabs">
        <button className={tab === 'stremio' ? 'active' : ''} onClick={() => { setTab('stremio'); setInstallError(''); }}><Blocks size={18} /><span>Stremio addons<small>Catalogs, subtitles & streams</small></span><b>{addons.length}</b></button>
        <button className={tab === 'nuvio' ? 'active' : ''} onClick={() => { setTab('nuvio'); setInstallError(''); }}><Zap size={18} /><span>Nuvio plugins<small>Repositories & scrapers</small></span><b>{repositories.length}</b></button>
        <button className={tab === 'jsplugins' ? 'active' : ''} onClick={() => { setTab('jsplugins'); setInstallError(''); }}><Package size={18} /><span>JS plugins<small>Scraper & Vega repos</small></span><b>{activePlugins}</b></button>
        <button className={tab === 'cloudstream' ? 'active' : ''} onClick={() => { setTab('cloudstream'); setInstallError(''); }}><Boxes size={18} /><span>CloudStream<small>Native .cs3 extensions</small></span><b>→</b></button>
        <button className={tab === 'directory' ? 'active' : ''} onClick={() => { setTab('directory'); setInstallError(''); }}><Compass size={18} /><span>1-Click Directory<small>Subtitles, anime & catalogs</small></span><b>{CURATED_EXTENSIONS.length}</b></button>
        <button className={tab === 'hikari' ? 'active' : ''} onClick={() => { setTab('hikari'); setInstallError(''); }}><Package size={18} /><span>Hikari<small>Native .hiki extensions</small></span><b>→</b></button>
        <button className={tab === 'ecosystems' ? 'active' : ''} onClick={() => { setTab('ecosystems'); setInstallError(''); }}><Sparkles size={18} /><span>Ecosystems<small>Sora · SkyStream · Zangetsu · AnymeX</small></span><b>4</b></button>
        <button className={tab === 'rulescraper' ? 'active' : ''} onClick={() => { setTab('rulescraper'); setInstallError(''); }}><Braces size={18} /><span>Rule sources<small>JSON-rule scrapers</small></span><b>→</b></button>
      </div>

      {tab !== 'directory' && tab !== 'cloudstream' && tab !== 'ecosystems' && tab !== 'hikari' && tab !== 'rulescraper' && (
        <section className="install-panel">
          <div className="install-panel-title"><span>{tab === 'stremio' ? <Blocks size={20} /> : tab === 'jsplugins' ? <Package size={20} /> : <Zap size={20} />}</span><div><h2>{tab === 'stremio' ? 'Add a Stremio addon' : tab === 'jsplugins' ? 'Add a JS plugin repository' : 'Add a Nuvio repository'}</h2><p>{tab === 'stremio'
            ? 'Paste a manifest URL or stremio:// link. Subtitle addons like OpenSubtitles work automatically.'
            : tab === 'jsplugins'
              ? 'Paste a repo.json, a scraper list, or a Vega manifest. Its scripts run in the sandbox, and can only reach public addresses.'
              : 'Paste the repository URL. PRAHA fetches its manifest and runs scrapers with Android native HTTP.'}</p></div></div>
          <form onSubmit={install} className="install-form">
            <div><Search size={17} /><input value={installUrl} onChange={(event) => { setInstallUrl(event.target.value); setInstallError(''); }} placeholder={tab === 'stremio' ? 'https://addon.example/manifest.json' : tab === 'jsplugins' ? 'https://github.com/user/plugins/repo.json' : 'https://github.com/user/nuvio-repository'} aria-label="Extension URL" /></div>
            <button className="button button-primary" disabled={installing}>{installing ? <RefreshCw size={17} className="spin" /> : <Plug size={17} />}{installing ? 'Installing…' : 'Install'}</button>
          </form>
          {installError && <p className="install-error"><CircleAlert size={15} />{installError}</p>}
          <p className="install-hint"><ShieldCheck size={14} /> Use ↑ / ↓ arrows below to prioritize which providers return streams first.</p>
        </section>
      )}

      {tab === 'directory' && (
        <section className="directory-section">
          <div className="installed-heading">
            <div>
              <h2>Community Addon Directory</h2>
              <p>One-tap official & open-source subtitle, anime, and catalog addons. No media is bundled.</p>
            </div>
            <span>{CURATED_EXTENSIONS.length + catalogAddons.length} available</span>
          </div>
          <div className="directory-grid">
            {CURATED_EXTENSIONS.map((item) => {
              const installed = isCuratedInstalled(item);
              return (
                <article className="directory-card" key={item.id}>
                  <div className="directory-card-head">
                    <span className="directory-cat">{item.category}</span>
                    {item.badge && <span className="directory-badge">{item.badge}</span>}
                  </div>
                  <h3>{item.name}</h3>
                  <p>{item.description}</p>
                  <div className="directory-actions">
                    {item.configureUrl && (
                      <a className="button button-secondary button-small" href={item.configureUrl} target="_blank" rel="noreferrer">
                        <Settings2 size={14} /> Configure <ExternalLink size={12} />
                      </a>
                    )}
                    <button
                      className={`button button-small ${installed ? 'button-secondary' : 'button-primary'}`}
                      disabled={installed || busy === item.manifestUrl}
                      onClick={() => installFromUrl(item.manifestUrl, item.kind)}
                    >
                      {installed ? <><Check size={14} /> Installed</> : busy === item.manifestUrl ? <><RefreshCw size={14} className="spin" /> Installing…</> : <><Plug size={14} /> Install</>}
                    </button>
                  </div>
                </article>
              );
            })}

            {catalogAddons.map((disc) => {
              const installed = addons.some((a) => a.manifest.id === disc.manifest.id || a.manifestUrl === disc.transportUrl);
              return (
                <article className="directory-card" key={disc.transportUrl}>
                  <div className="directory-card-head">
                    <span className="directory-cat">Addon Catalog</span>
                  </div>
                  <h3>{disc.manifest.name}</h3>
                  <p>{disc.manifest.description || `v${disc.manifest.version}`}</p>
                  <div className="directory-actions">
                    <button
                      className={`button button-small ${installed ? 'button-secondary' : 'button-primary'}`}
                      disabled={installed || busy === disc.transportUrl}
                      onClick={() => installFromUrl(disc.transportUrl, 'stremio')}
                    >
                      {installed ? <><Check size={14} /> Installed</> : busy === disc.transportUrl ? <><RefreshCw size={14} className="spin" /> Installing…</> : <><Plug size={14} /> Install</>}
                    </button>
                  </div>
                </article>
              );
            })}
          </div>
        </section>
      )}

      {tab === 'hikari' && <HikariExtensionsPanel adult={allowsAdult(settings, profile)} onOpen={(item) => onOpenHikari?.(item)} />}
      {tab === 'ecosystems' && <EcosystemsPanel notify={(message) => notify(message)} />}
      {tab === 'rulescraper' && <RuleScraperPanel onOpen={(item) => onOpenRuleScraper?.(item)} />}

      {tab !== 'directory' && tab !== 'cloudstream' && tab !== 'ecosystems' && tab !== 'hikari' && (
        <div className="installed-heading">
          <div>
            <h2>Installed {tab === 'stremio' ? 'addons' : 'repositories'}</h2>
            <p>{tab === 'stremio' ? 'Toggle, configure, or reorder sources across PRAHA.' : 'Control each repository, configure scraper settings, and test connections.'}</p>
          </div>
          <span>{tab === 'stremio' ? addons.length : repositories.length} total</span>
        </div>
      )}

      {tab === 'stremio' && (
        <div className="extension-list">
          {addons.map((addon, index) => {
            const isExpanded = expanded === addon.manifestUrl;
            const configureUrl = getAddonConfigureUrl(addon);
            return (
              <article className={`extension-card ${!addon.enabled ? 'disabled' : ''}`} key={addon.manifestUrl}>
                <div className="extension-card-main">
                  <div className="extension-logo"><AddonLogo src={addon.manifest.logo} /></div>
                  <div className="extension-info">
                    <div className="extension-title">
                      <h3>{addon.renamedTitle || addon.manifest.name}</h3>
                      <span>v{addon.manifest.version}</span>
                      {addon.enabled && <span className="active-badge"><i />ACTIVE</span>}
                    </div>
                    <p>{addon.manifest.description || 'Stremio addon'}</p>
                    <div className="resource-badges">
                      {resourceNames(addon).map((resource) => <span key={resource}>{resource}</span>)}
                      {addon.manifest.catalogs.length > 0 && <span>{addon.manifest.catalogs.length} catalogs</span>}
                    </div>
                  </div>
                  <div className="extension-actions">
                    <button className="icon-button" disabled={index === 0} onClick={() => setAddons((cur) => moveItem(cur, index, -1))} aria-label="Move addon up" title="Higher priority"><ArrowUp size={15} /></button>
                    <button className="icon-button" disabled={index === addons.length - 1} onClick={() => setAddons((cur) => moveItem(cur, index, 1))} aria-label="Move addon down" title="Lower priority"><ArrowDown size={15} /></button>
                    {configureUrl && (
                      <a className="icon-button" href={configureUrl} target="_blank" rel="noreferrer" aria-label={`Configure ${addon.manifest.name}`} title="Configure addon">
                        <Settings2 size={16} />
                      </a>
                    )}
                    <button
                      className="icon-button"
                      onClick={() => {
                        const next = window.prompt('Rename addon', addon.renamedTitle || addon.manifest.name);
                        if (next === null) return;
                        const clean = next.trim();
                        setAddons((current) => current.map((entry) => entry.manifestUrl === addon.manifestUrl ? { ...entry, renamedTitle: clean || undefined } : entry));
                      }}
                      aria-label={`Rename ${addon.manifest.name}`}
                      title="Rename addon"
                    >
                      <Pencil size={15} />
                    </button>
                    <Toggle checked={addon.enabled} onChange={(enabled) => setAddons((current) => current.map((entry) => entry.manifestUrl === addon.manifestUrl ? { ...entry, enabled } : entry))} label={`${addon.enabled ? 'Disable' : 'Enable'} ${addon.manifest.name}`} />
                    <button className="icon-button" onClick={() => refreshAddon(addon)} disabled={busy === addon.manifestUrl} aria-label={`Refresh ${addon.manifest.name}`}><RefreshCw size={17} className={busy === addon.manifestUrl ? 'spin' : ''} /></button>
                    <button className="icon-button danger" onClick={() => {
                      if (!window.confirm(`Remove the ${addon.manifest.name} addon?`)) return;
                      setAddons((current) => current.filter((entry) => entry.manifestUrl !== addon.manifestUrl));
                      notify(`${addon.manifest.name} removed.`);
                    }} aria-label={`Remove ${addon.manifest.name}`}><Trash2 size={17} /></button>
                    <button className="icon-button" onClick={() => setExpanded(isExpanded ? null : addon.manifestUrl)} aria-label="Show addon details">{isExpanded ? <ChevronUp size={17} /> : <ChevronDown size={17} />}</button>
                  </div>
                </div>
                {isExpanded && (
                  <div className="extension-details">
                    <span><b>Manifest</b>{addon.manifestUrl}</span>
                    <span><b>Addon ID</b>{addon.manifest.id}</span>
                    <span><b>Updated</b>{new Date(addon.updatedAt).toLocaleDateString()}</span>
                    <div className="extension-feature-toggles" role="group" aria-label="Addon feature switches">
                      {(['catalog', 'search', 'streams'] as const).map((feature) => {
                        const active = addon.features?.[feature] !== false;
                        return (
                          <button
                            key={feature}
                            type="button"
                            className={active ? 'active' : ''}
                            onClick={() => setAddons((current) => current.map((entry) => entry.manifestUrl === addon.manifestUrl
                              ? { ...entry, features: { ...entry.features, [feature]: !active } }
                              : entry))}
                          >
                            {feature === 'catalog' ? 'Catalogs' : feature === 'search' ? 'Search' : 'Streams'} {active ? 'on' : 'off'}
                          </button>
                        );
                      })}
                    </div>
                    {addon.manifest.catalogs.length > 0 && (
                      <div>{addon.manifest.catalogs.map((catalog) => <span key={`${catalog.type}-${catalog.id}`}>{catalog.name || catalog.id} · {catalog.type}</span>)}</div>
                    )}
                  </div>
                )}
              </article>
            );
          })}
          {!addons.length && <div className="empty-state extension-empty"><span><PackageOpen size={27} /></span><h2>No Stremio addons yet</h2><p>Install a manifest above or browse the 1-Click Directory tab.</p></div>}
        </div>
      )}

      {tab === 'nuvio' && (
        <div className="extension-list">
          {repositories.map((repository, index) => {
            const isExpanded = expanded === repository.manifestUrl || repository.scrapers.length > 0;
            return (
              <article className={`extension-card repository-card ${!repository.enabled ? 'disabled' : ''}`} key={repository.manifestUrl}>
                <div className="extension-card-main">
                  <div className="extension-logo nuvio"><Zap size={24} /></div>
                  <div className="extension-info"><div className="extension-title"><h3>{repository.name}</h3><span>v{repository.version}</span>{repository.enabled && <span className="active-badge"><i />ACTIVE</span>}</div><p>{repository.description || `Nuvio repository by ${repository.author || shortUrl(repository.manifestUrl)}`}</p><div className="resource-badges"><span>{repository.scrapers.length} providers</span><span>{shortUrl(repository.manifestUrl)}</span></div></div>
                  <div className="extension-actions">
                    <button className="icon-button" disabled={index === 0} onClick={() => setRepositories((cur) => moveItem(cur, index, -1))} aria-label="Move repository up"><ArrowUp size={15} /></button>
                    <button className="icon-button" disabled={index === repositories.length - 1} onClick={() => setRepositories((cur) => moveItem(cur, index, 1))} aria-label="Move repository down"><ArrowDown size={15} /></button>
                    <Toggle checked={repository.enabled} onChange={(enabled) => setRepositories((current) => current.map((entry) => entry.manifestUrl === repository.manifestUrl ? { ...entry, enabled } : entry))} label={`Toggle ${repository.name}`} />
                    <button className="icon-button" onClick={() => refreshRepository(repository)} disabled={busy === repository.manifestUrl} aria-label={`Refresh ${repository.name}`}><RefreshCw size={17} className={busy === repository.manifestUrl ? 'spin' : ''} /></button>
                    <button className="icon-button danger" onClick={() => {
                      if (!window.confirm(`Remove the ${repository.name} repository and its provider settings?`)) return;
                      setRepositories((current) => current.filter((entry) => entry.manifestUrl !== repository.manifestUrl));
                      notify(`${repository.name} removed.`);
                    }} aria-label={`Remove ${repository.name}`}><Trash2 size={17} /></button>
                  </div>
                </div>
                {isExpanded && (
                  <div className="scraper-list">
                    {repository.scrapers.map((scraper) => (
                      <div className="scraper-row" key={scraper.id}>
                        <span className="scraper-icon"><Zap size={16} /></span>
                        <div>
                          <strong>{scraper.name}<small>v{scraper.version}</small></strong>
                          <p>{scraper.description || scraper.supportedTypes.join(' · ')}{scraper.contentLanguage?.length ? ` · ${scraper.contentLanguage.join(', ').toUpperCase()}` : ''}</p>
                        </div>
                        <span className={`scraper-status ${scraper.enabled ? '' : 'paused'}`}>{scraper.enabled ? 'Ready' : 'Paused'}</span>
                        <button className="test-button" onClick={() => openScraperSettings(scraper)} title="Configure scraper">
                          <Sliders size={14} /> Settings
                        </button>
                        <button className="test-button" onClick={() => testScraper(scraper, repository.name)} disabled={busy === scraper.id}>
                          {busy === scraper.id ? <RefreshCw size={14} className="spin" /> : <Play size={14} />} Test
                        </button>
                        <Toggle
                          checked={scraper.enabled}
                          onChange={(enabled) => setRepositories((current) => current.map((repo) => repo.manifestUrl === repository.manifestUrl ? { ...repo, scrapers: repo.scrapers.map((entry) => entry.id === scraper.id ? { ...entry, enabled: enabled && entry.manifestEnabled } : entry) } : repo))}
                          label={`Toggle ${scraper.name}`}
                        />
                      </div>
                    ))}
                  </div>
                )}
              </article>
            );
          })}
          {!repositories.length && <div className="empty-state extension-empty nuvio-empty"><span><PackageOpen size={27} /></span><h2>Your plugin shelf is empty</h2><p>Add a Nuvio repository above. Its providers appear here with individual controls, scraper settings, and stream testing.</p><div className="empty-features"><span><Check size={14} /> Android CORS bypass</span><span><Check size={14} /> Scraper settings</span><span><Check size={14} /> Stream testing</span></div></div>}
        </div>
      )}

      {tab === 'jsplugins' && (
        <PluginBrowser
          installed={pluginRepositories}
          onInstall={(url) => installFromUrl(url, 'jsplugins')}
          busyUrl={busy}
          failure={browserFailure}
          allowAdult={allowsAdult(settings, profile)}
        />
      )}

      {tab === 'jsplugins' && (
        <div className="extension-list">
          {pluginRepositories.map((repo) => {
            const isOpen = expanded === repo.url;
            return (
              <article className={`extension-card repository-card ${!repo.enabled ? 'disabled' : ''}`} key={repo.url}>
                <div className="extension-card-main">
                  <div className="extension-logo nuvio"><Package size={24} /></div>
                  <div className="extension-info">
                    <div className="extension-title">
                      <h3>{repo.name}</h3>
                      <span>{repo.kind === 'vega' ? 'Vega manifest' : repo.kind === 'scrapers' ? 'Scraper list' : 'Repo file'}</span>
                      {repo.enabled && <span className="active-badge"><i />ACTIVE</span>}
                    </div>
                    <p>{repo.plugins.filter((plugin) => plugin.enabled).length} of {repo.plugins.length} plugins enabled</p>
                    <div className="resource-badges"><span>{shortUrl(repo.url)}</span></div>
                  </div>
                  <div className="extension-actions">
                    <Toggle checked={repo.enabled} onChange={(enabled) => setPluginRepositories((current) => current.map((entry) => entry.url === repo.url ? { ...entry, enabled } : entry))} label={`Toggle ${repo.name}`} />
                    <button className="icon-button" onClick={() => setExpanded(isOpen ? null : repo.url)} aria-label={`Show plugins of ${repo.name}`}>{isOpen ? <ChevronUp size={17} /> : <ChevronDown size={17} />}</button>
                    <button className="icon-button" onClick={() => refreshPluginRepo(repo)} disabled={busy === repo.url} aria-label={`Refresh ${repo.name}`}><RefreshCw size={17} className={busy === repo.url ? 'spin' : ''} /></button>
                    <button className="icon-button danger" onClick={() => {
                      if (!window.confirm(`Remove the ${repo.name} plugin repository?`)) return;
                      setPluginRepositories((current) => current.filter((entry) => entry.url !== repo.url));
                      notify(`${repo.name} removed.`);
                    }} aria-label={`Remove ${repo.name}`}><Trash2 size={17} /></button>
                  </div>
                </div>
                {isOpen && (
                  <div className="scraper-list">
                    {repo.plugins.some((plugin) => (plugin.catalogs?.length ?? 0) > 0) && (
                      <p className="scraper-hint">
                        The switch on the right of a plugin with lists turns its catalogs on in Home, Discover and
                        search; its titles then open on their own pages. Off still finds sources for what you play.
                      </p>
                    )}
                    {repo.plugins.map((plugin) => {
                      const browsed = browsePlugins(repo).includes(plugin.id);
                      const listsSomething = (plugin.catalogs?.length ?? 0) > 0;
                      return (
                        <div className="scraper-row" key={plugin.id}>
                          <span className="scraper-icon"><Package size={16} /></span>
                          <div>
                            <strong>{plugin.name}<small>{plugin.version ? `v${plugin.version}` : plugin.vega ? 'vega' : 'js'}</small></strong>
                            <p>
                              {plugin.types.join(' · ')}{plugin.note ? ` · ${plugin.note}` : ''}
                              {listsSomething ? ` · ${plugin.catalogs!.length} list${plugin.catalogs!.length === 1 ? '' : 's'}` : ''}
                            </p>
                          </div>
                          <span className={`scraper-status ${plugin.enabled ? '' : 'paused'}`}>{plugin.enabled ? 'Ready' : 'Paused'}</span>
                          {/* Two switches, as upstream: one runs the plugin, the other puts
                              its catalogs on the browsing pages. A plugin that lists
                              nothing has only the first. */}
                          {listsSomething ? (
                            <Toggle
                              checked={plugin.enabled && browsed}
                              onChange={(on) => setPluginRepositories((current) => current.map((entry) => (
                                entry.url === repo.url ? setPluginBrowse(entry, plugin.id, on) : entry
                              )))}
                              label={`Show ${plugin.name}'s catalogs`}
                            />
                          ) : null}
                          <Toggle
                            checked={plugin.enabled}
                            onChange={(enabled) => setPluginRepositories((current) => current.map((entry) => entry.url === repo.url ? setPluginEnabled(entry, plugin.id, enabled) : entry))}
                            label={`Toggle ${plugin.name}`}
                          />
                        </div>
                      );
                    })}
                  </div>
                )}
              </article>
            );
          })}
          {!pluginRepositories.length && <div className="empty-state extension-empty nuvio-empty"><span><PackageOpen size={27} /></span><h2>No JS plugin repositories</h2><p>Add a repository above. PRAHA runs its scripts in a sandbox — no page access, and outbound requests are limited to public addresses.</p><div className="empty-features"><span><Check size={14} /> Sandboxed scripts</span><span><Check size={14} /> Scraper lists & Vega</span><span><Check size={14} /> Per-plugin control</span></div></div>}
        </div>
      )}

      {tab === 'cloudstream' && (
        <section className="cloudstream-addon-section">
          <div className="installed-heading">
            <div>
              <h2>CloudStream extensions</h2>
              <p>
                CloudStream ships its sources as <code>.cs3</code> packages — Android bytecode that
                has to run on the device. Manage repositories, install extensions and browse their
                catalogs from the dedicated screen.
              </p>
            </div>
            <span>{cloudStreamAvailable() ? 'Available on this device' : 'Android only'}</span>
          </div>
          <div className="cloudstream-addon-card">
            <span className="extension-logo nuvio"><Boxes size={24} /></span>
            <div>
              <h3>CloudStream</h3>
              <p>Real extension support: repositories, <code>.cs3</code> install/update, providers, home rows and search.</p>
            </div>
            <button className="button button-primary" onClick={onOpenCloudStream}>
              {cloudStreamAvailable() ? 'Open CloudStream' : 'Learn more'} <ArrowUpRight size={15} />
            </button>
          </div>
        </section>
      )}

      <div className="extension-footer"><div><ShieldCheck size={18} /><p><strong>Android Native Networking</strong>Inside the PRAHA Android APK, Stremio addons and Nuvio scrapers automatically route blocked requests and custom stream headers through PRAHA’s native Android HTTP & local stream proxy.</p></div><a href={tab === 'nuvio' ? 'https://github.com/NuvioMedia/NuvioMobile' : 'https://github.com/Stremio/stremio-addon-sdk'} target="_blank" rel="noreferrer">View project docs <ArrowUpRight size={15} /></a></div>
    </div>
  );
};

export default ExtensionsView;
