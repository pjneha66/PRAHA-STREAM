// Minimal axios for the plugin sandbox: enough for plugin scripts and for
// vegaRuntime, which installs its own adapter on `defaults.adapter`.
const g: any = globalThis;

export class AxiosError extends Error {
  code?: string;
  config?: any;
  request?: any;
  response?: any;
  isAxiosError = true;
  constructor(message: string, code?: string, config?: any, request?: any, response?: any) {
    super(message);
    this.name = 'AxiosError';
    this.code = code;
    this.config = config;
    this.request = request;
    this.response = response;
  }
}

function plainHeaders(raw: any): Record<string, string> {
  const out: Record<string, string> = {};
  if (!raw) return out;
  if (typeof raw.toJSON === 'function') raw = raw.toJSON();
  if (typeof raw.forEach === 'function' && !Array.isArray(raw)) {
    raw.forEach((v: any, k: any) => { if (v != null) out[String(k)] = String(v); });
    return out;
  }
  if (Array.isArray(raw)) {
    for (const e of raw) if (e && e.length >= 2 && e[1] != null) out[String(e[0])] = String(e[1]);
    return out;
  }
  for (const k of Object.keys(raw)) if (raw[k] != null) out[k] = String(raw[k]);
  return out;
}

export class AxiosHeaders {
  [key: string]: any;
  constructor(init: any = {}) {
    const map = plainHeaders(init);
    for (const k of Object.keys(map)) this[k] = map[k];
    this._map = map;
  }
  get(name: string) { const map = plainHeaders(this); const key = Object.keys(map).find((k) => k.toLowerCase() === String(name).toLowerCase()); return key ? map[key] : null; }
  set(name: string, value: any) { (this as any)[name] = value == null ? undefined : String(value); }
  has(name: string) { return this.get(name) != null; }
  delete(name: string) { const key = Object.keys(plainHeaders(this)).find((k) => k.toLowerCase() === String(name).toLowerCase()); if (key) delete (this as any)[key]; }
  toJSON() { return plainHeaders(this); }
}

function withParams(url: string, params: any): string {
  if (!params) return url;
  const q = typeof params.toString === 'function' && params.constructor !== Object
    ? params.toString()
    : Object.keys(params).filter((k) => params[k] != null).map((k) => {
        const v = params[k];
        return (Array.isArray(v) ? v : [v]).map((x: unknown) => `${encodeURIComponent(k)}=${encodeURIComponent(String(x))}`).join('&');
      }).join('&');
  return q ? `${url}${url.includes('?') ? '&' : '?'}${q}` : url;
}

function merge(base: any, config: any): any {
  const out = { ...base, ...config };
  out.headers = { ...plainHeaders(base && base.headers), ...plainHeaders(config && config.headers) };
  return out;
}

async function defaultRequest(instance: any, config: any): Promise<any> {
  if (typeof config === 'string') config = { url: config };
  const cfg = merge(instance.defaults, config || {});
  let url = String(cfg.url || '');
  if (cfg.baseURL && !/^https?:/i.test(url)) url = `${String(cfg.baseURL).replace(/\/+$/, '')}/${url.replace(/^\/+/, '')}`;
  url = withParams(url, cfg.params);
  const headers = plainHeaders(cfg.headers);
  let body = cfg.data;
  if (body != null && typeof body !== 'string') {
    body = typeof body.toString === 'function' && body.constructor !== Object && !Array.isArray(body) ? body.toString() : JSON.stringify(body);
  }
  const adapter = cfg.adapter || instance.defaults.adapter;
  if (typeof adapter === 'function') return adapter({ ...cfg, url, headers, data: body });
  const r = await g.http(url, { method: String(cfg.method || 'GET').toUpperCase(), headers, body: body == null ? null : body, timeout: cfg.timeout });
  if (!r || !r.status) {
    throw new AxiosError(`Network Error: ${(r && r.error) || ''}`, 'ERR_NETWORK', cfg, { url }, undefined);
  }
  let data: any = r.text;
  if (cfg.responseType !== 'text') {
    try { data = r.text ? JSON.parse(r.text) : ''; } catch { data = r.text; }
  }
  const res = { data, status: r.status, statusText: '', headers: new AxiosHeaders(r.headers || {}), config: cfg, request: { url, responseURL: r.url || url } };
  const ok = typeof cfg.validateStatus === 'function' ? cfg.validateStatus(r.status) : r.status >= 200 && r.status < 300;
  if (!ok) throw new AxiosError(`Request failed with status code ${r.status}`, r.status >= 500 ? 'ERR_BAD_RESPONSE' : 'ERR_BAD_REQUEST', cfg, res.request, res);
  return res;
}

function createInstance(defaults: any): any {
  const instance: any = function (config: any) { return defaultRequest(instance, config); };
  instance.defaults = { headers: { common: {} }, ...defaults };
  instance.interceptors = {
    request: { handlers: [], use(fn: any) { this.handlers.push(fn); return this.handlers.length - 1; }, eject() {} },
    response: { handlers: [], use(fn: any) { this.handlers.push(fn); return this.handlers.length - 1; }, eject() {} },
  };
  const method = (name: string, hasData: boolean) => (url: string, dataOrConfig?: any, maybeConfig?: any) => {
    if (hasData) return defaultRequest(instance, { ...(maybeConfig || {}), url, method: name, data: dataOrConfig });
    return defaultRequest(instance, { ...(dataOrConfig || {}), url, method: name });
  };
  instance.request = (config: any) => defaultRequest(instance, config);
  instance.get = method('get', false);
  instance.delete = method('delete', false);
  instance.head = method('head', false);
  instance.options = method('options', false);
  instance.post = method('post', true);
  instance.put = method('put', true);
  instance.patch = method('patch', true);
  instance.create = (cfg: any) => createInstance(merge(instance.defaults, cfg || {}));
  instance.AxiosError = AxiosError;
  instance.AxiosHeaders = AxiosHeaders;
  instance.getUri = (cfg: any) => String((cfg && cfg.url) || '');
  return instance;
}

const axios = createInstance({});
export default axios;
