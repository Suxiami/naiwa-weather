// 奶娃天气接口 Worker
// 聚合多数据源投票算共识: 和风 / 彩云 / 心知 / 中央气象台站实况 / Open-Meteo 五模型
// (ECMWF、GFS、ICON、GRAPES 中国气象局、GSM 日本) / MET 挪威。
// 每家一票不加权; 显示排序国内源整组在前。
// 密钥全部走 Worker secret, 代码里没有任何凭据:
//   API_TOKEN        App 访问令牌 (请求头 X-Api-Token)
//   CAIYUN_TOKEN     彩云天气 token
//   SENIVERSE_KEY    心知天气私钥
//   QW_PRIVATE_KEY   和风 Ed25519 私钥 (PEM 或 PKCS8 base64)
//   QW_HOST / QW_DEVELOPER_ID / QW_PROJECT_ID / QW_CREDENTIAL_ID  和风项目标识
// 缓存频率 (保守, 按各家免费额度): 彩云 1 小时, 其余 30 分钟。
// 刷新失败时用 6 小时内旧缓存兜底, 失败后 15 分钟退避不重试。

const TTL = { caiyun: 3600, qweather: 1800, seniverse: 1800, openmeteo: 1800, met: 1800, nmc: 1800, amap: 3600, baidu: 3600, archive: 2592000 };
const STALE_MAX = 6 * 3600;
const FAIL_BACKOFF = 900;

const WMO = {0:"晴",1:"晴",2:"多云",3:"阴",45:"雾",48:"雾",51:"毛毛雨",53:"毛毛雨",55:"毛毛雨",
56:"冻雨",57:"冻雨",61:"小雨",63:"中雨",65:"大雨",66:"冻雨",67:"冻雨",71:"小雪",73:"中雪",
75:"大雪",77:"雪",80:"阵雨",81:"阵雨",82:"暴雨",85:"阵雪",86:"阵雪",95:"雷阵雨",96:"雷阵雨",99:"雷阵雨"};
const MET = {clearsky:"晴",fair:"晴",partlycloudy:"多云",cloudy:"阴",fog:"雾",
lightrain:"小雨",rain:"中雨",heavyrain:"大雨",lightrainshowers:"阵雨",rainshowers:"阵雨",
heavyrainshowers:"暴雨",lightsnow:"小雪",snow:"中雪",heavysnow:"大雪",sleet:"雨夹雪",
lightsleet:"雨夹雪",heavysleet:"雨夹雪",rainandthunder:"雷阵雨",lightrainandthunder:"雷阵雨",
lightssleetshowersandthunder:"雷阵雨",snowshowers:"阵雪",lightsnowshowers:"阵雪",
heavysnowshowers:"暴雪",rainshowersandthunder:"雷阵雨",heavyrainshowersandthunder:"雷阵雨"};
const SKY = {CLEAR_DAY:"晴",CLEAR_NIGHT:"晴",PARTLY_CLOUDY_DAY:"多云",PARTLY_CLOUDY_NIGHT:"多云",
CLOUDY:"阴",LIGHT_HAZE:"雾",MODERATE_HAZE:"雾",HEAVY_HAZE:"雾",LIGHT_RAIN:"小雨",
MODERATE_RAIN:"中雨",HEAVY_RAIN:"大雨",STORM_RAIN:"暴雨",FOG:"雾",LIGHT_SNOW:"小雪",
MODERATE_SNOW:"中雪",HEAVY_SNOW:"大雪",STORM_SNOW:"暴雪",DUST:"浮尘",SAND:"沙尘",WIND:"大风"};
const QW_NORM = {"晴间多云":"多云","少云":"晴"};
const ORDER = {"和风":0,"彩云":1,"GRAPES":2,"心知":3,"高德":3.6,"百度":3.7,"ECMWF":4,"GFS":5,"ICON":6,"GSM":7,"MET":8};
const MODELS = [["ecmwf_ifs025","ECMWF"],["gfs_seamless","GFS"],["icon_seamless","ICON"],
                ["cma_grapes_global","GRAPES"],["jma_seamless","GSM"]];

const norm = (c) => QW_NORM[c] || c;
const round1 = (x) => (x == null || isNaN(x)) ? null : Math.round(x * 10) / 10;
const median = (a) => {
  const s = a.filter((x) => x != null && !isNaN(x)).sort((x, y) => x - y);
  if (!s.length) return null;
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};
function vote(rows) {
  const detail = {};
  for (const r of rows) if (r.condition) detail[r.condition] = (detail[r.condition] || 0) + 1;
  let top = null, topN = 0;
  for (const [c, n] of Object.entries(detail)) if (n > topN) { top = c; topN = n; }
  const total = Object.values(detail).reduce((a, b) => a + b, 0);
  return { condition: top, votes: total ? `${topN}/${total}` : null, voteDetail: detail };
}
const orderOf = (name) => name && name.startsWith("中央气象台") ? 3.5 : (ORDER[name] ?? 99);
const sortSources = (rows) => rows.sort((a, b) => orderOf(a.source) - orderOf(b.source));

// 时效衰减: 数据越旧温度影响越小。半衰期 3 小时, 下限 0.1:
// 30 分钟缓存约 0.89, 1 小时约 0.79, 旧缓存兜底 6 小时约 0.25。
// 实现方式是向各源中位数收缩 (见 shrinkTemps), 状况投票不受影响。
const freshFactor = (ageSec) =>
  ageSec == null ? 1 : Math.max(0.1, Math.pow(0.5, ageSec / (3 * 3600)));
function shrinkTemps(rows, getTemp, factorOf) {
  const ref = median(rows.map(getTemp));
  if (ref == null) return rows.map(getTemp);
  return rows.map((r) => {
    const t = getTemp(r);
    return t == null ? null : ref + factorOf(r) * (t - ref);
  });
}

// ---------- 缓存 (Cache API, 按源分开; 坐标取 2 位小数约 1km 粒度) ----------
async function cachedJSON(source, key, fetchFn) {
  return (await cachedJSONWithAge(source, key, fetchFn)).data;
}

// 同 cachedJSON, 额外返回数据年龄 (秒), 时效衰减用
async function cachedJSONWithAge(source, key, fetchFn) {
  const ttl = TTL[source] || 1800;
  const cacheKey = new Request(`https://cache.naiwa-weather.internal/${source}/${encodeURIComponent(key)}`);
  const cache = caches.default;
  let stale = null;
  try {
    const hit = await cache.match(cacheKey);
    if (hit) {
      const body = await hit.json();
      const age = Date.now() / 1000 - body.fetchedAt;
      if (age < ttl) return { data: body.data, ageSec: age };
      if (age < Math.max(STALE_MAX, ttl)) stale = body;
      if (body.failAt && Date.now() / 1000 - body.failAt < FAIL_BACKOFF && stale) {
        return { data: stale.data, ageSec: Date.now() / 1000 - stale.fetchedAt };
      }
    }
  } catch (_) { /* 缓存不可用时直连 */ }
  try {
    const data = await fetchFn();
    try {
      await cache.put(cacheKey, new Response(
        JSON.stringify({ fetchedAt: Date.now() / 1000, data }),
        { headers: { "Cache-Control": `public, max-age=${Math.max(STALE_MAX, ttl)}`, "Content-Type": "application/json" } }));
    } catch (_) {}
    return { data, ageSec: 0 };
  } catch (e) {
    if (stale) {
      try {
        await cache.put(cacheKey, new Response(
          JSON.stringify({ ...stale, failAt: Date.now() / 1000 }),
          { headers: { "Cache-Control": `public, max-age=${STALE_MAX}`, "Content-Type": "application/json" } }));
      } catch (_) {}
      return { data: stale.data, ageSec: Date.now() / 1000 - stale.fetchedAt };
    }
    throw e;
  }
}

async function fetchJSON(url, headers = {}) {
  const r = await fetch(url, { headers });
  if (!r.ok) throw new Error(`HTTP ${r.status}`);
  return r.json();
}

// ---------- 和风 JWT (Ed25519, WebCrypto) ----------
let qwKeyPromise = null;
function b64url(buf) {
  return btoa(String.fromCharCode(...new Uint8Array(buf)))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
async function qweatherJWT(env) {
  if (!qwKeyPromise) {
    const raw = env.QW_PRIVATE_KEY.replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
    const der = Uint8Array.from(atob(raw), (c) => c.charCodeAt(0));
    qwKeyPromise = crypto.subtle.importKey("pkcs8", der, { name: "Ed25519" }, false, ["sign"]);
  }
  const key = await qwKeyPromise;
  const now = Math.floor(Date.now() / 1000);
  const enc = new TextEncoder();
  const input =
    b64url(enc.encode(JSON.stringify({ alg: "EdDSA", kid: env.QW_CREDENTIAL_ID }))) + "." +
    b64url(enc.encode(JSON.stringify({ iss: env.QW_DEVELOPER_ID, sub: env.QW_PROJECT_ID, iat: now - 30, exp: now + 900 })));
  const sig = await crypto.subtle.sign("Ed25519", key, enc.encode(input));
  return input + "." + b64url(sig);
}
async function qweather(env, path) {
  const jwt = await qweatherJWT(env);
  return fetchJSON(`https://${env.QW_HOST}${path}`, { Authorization: `Bearer ${jwt}` });
}

// ---------- 各源抓取与归一化 ----------
// 统一结构: { current:{source,condition,temp,feelsLike,humidity,windKmh,rainProb},
//             hourly: Map<epochHour,{source,condition,temp,rainProb}>,
//             daily: Map<dateStr,{source,condition,tmax,tmin,rainProb}> }
const hourEpoch = (ms) => Math.floor(ms / 3600000) * 3600;

async function srcQweather(env, lat, lon, locKey) {
  const [curW, hourlyW, dailyW, warning, minutely, air, indices] = await Promise.all([
    cachedJSONWithAge("qweather", `current:${locKey}`, () => qweather(env, `/weather/v1/current/${lat}/${lon}?lang=zh`)),
    cachedJSONWithAge("qweather", `hourly168:${locKey}`, () => qweather(env, `/weather/v1/hourly/${lat}/${lon}?hours=168&lang=zh&localTime=true`)),
    cachedJSONWithAge("qweather", `daily8:${locKey}`, () => qweather(env, `/weather/v1/daily/${lat}/${lon}?days=8&lang=zh&localTime=true`)),
    cachedJSON("qweather", `warning:${locKey}`, () => qweather(env, `/weatheralert/v1/current/${lat}/${lon}?lang=zh&localTime=true`)).catch(() => null),
    cachedJSON("qweather", `minutely:${locKey}`, () => qweather(env, `/v7/minutely/5m?location=${lon},${lat}&lang=zh`)).catch(() => null),
    // 空气质量/生活指数各多一次调用, 30 分钟缓存; 每月约 2*48*30=2880 次, 远低于基础组 5 万免费额度
    cachedJSON("qweather", `air:${locKey}`, () => qweather(env, `/airquality/v1/current/${lat}/${lon}?lang=zh`)).catch(() => null),
    cachedJSON("qweather", `indices:${locKey}`, () => qweather(env, `/v7/indices/1d?type=0&location=${lon},${lat}&lang=zh`)).catch(() => null),
  ]);
  const cur = curW.data, hourly = hourlyW.data, daily = dailyW.data;
  const out = { hourly: new Map(), daily: new Map(),
    ages: { current: curW.ageSec, hourly: hourlyW.ageSec, daily: dailyW.ageSec } };
  out.current = {
    source: "和风", condition: norm(cur.condition.text), temp: round1(cur.temperature.value),
    feelsLike: cur.feelsLike ? round1(cur.feelsLike.value) : null,
    humidity: cur.humidity != null ? Math.round(cur.humidity * 100) : null,
    windKmh: cur.wind ? Math.round(cur.wind.speed.value * 3.6) : null, rainProb: null,
  };
  out.extras = {
    pressure: cur.pressure ? Math.round(cur.pressure.value) : null,
    visibilityKm: cur.visibility ? round1(cur.visibility.value / 1000) : null,
    dewPoint: cur.dewPoint ? round1(cur.dewPoint.value) : null,
    uvIndex: cur.uvIndex ?? null,
    cloudCover: cur.cloudCover != null ? Math.round(cur.cloudCover * 100) : null,
    windDirDegree: cur.wind?.direction?.degree ?? null,
    windScale: cur.wind?.scale ?? null,
    windGustKmh: cur.windGust ? Math.round(cur.windGust.value * 3.6) : null,
    precipMm: cur.precipitation?.amount ? round1(cur.precipitation.amount.value) : null,
  };
  for (const h of hourly.hours || []) {
    out.hourly.set(hourEpoch(Date.parse(h.forecastTime)), {
      source: "和风", condition: norm(h.condition.text), temp: round1(h.temperature.value),
      feelsLike: h.feelsLike ? round1(h.feelsLike.value) : null,
      humidity: h.humidity != null ? Math.round(h.humidity * (h.humidity <= 1 ? 100 : 1)) : null,
      windKmh: h.wind?.speed ? Math.round(h.wind.speed.value * 3.6) : null,
      windDirDegree: h.wind?.direction?.degree ?? null,
      windGustKmh: h.windGust ? Math.round(h.windGust.value * 3.6) : null,
      uvIndex: h.uvIndex ?? null,
      pressure: h.pressure ? Math.round(h.pressure.value) : null,
      cloudCover: h.cloudCover != null ? Math.round(h.cloudCover * (h.cloudCover <= 1 ? 100 : 1)) : null,
      rainProb: h.precipitation?.probability != null ? Math.round(h.precipitation.probability * 100) : null,
    });
  }
  for (const d of daily.days || []) {
    const date = (d.forecastStartTime || d.forecastDate || d.date || "").slice(0, 10);
    if (!date) continue;
    out.daily.set(date, {
      source: "和风", condition: norm(d.daytime.condition.text),
      conditionDay: norm(d.daytime.condition.text),
      conditionNight: d.nighttime?.condition?.text ? norm(d.nighttime.condition.text) : null,
      sunrise: d.astro?.sunrise || null, sunset: d.astro?.sunset || null,
      moonrise: d.astro?.moonrise || null, moonset: d.astro?.moonset || null,
      moonPhase: d.astro?.moonPhase || null, uvMax: d.uvIndexMax ?? null,
      tmax: round1(d.temperatureMax.value), tmin: round1(d.temperatureMin.value),
      rainProb: d.daytime.precipitation?.probability != null ? Math.round(d.daytime.precipitation.probability * 100) : null,
    });
  }
  out.warnings = (warning?.alerts || warning?.warnings || []).map((a) => ({
    title: a.headline || a.title || "", sender: a.senderName || "",
    level: ({blue:"蓝色",yellow:"黄色",orange:"橙色",red:"红色"})[a.color?.code] || a.color?.text || "", type: a.eventType?.name || a.typeName || "",
    text: a.description || a.text || "", expireAt: a.expireTime || a.endTime || null,
  }));
  out.minutelySummary = minutely?.summary || null;
  out.minutely = (minutely?.minutely || []).map((m) => ({
    time: Math.floor(Date.parse(m.fxTime) / 1000), precip: parseFloat(m.precip) || 0, type: m.type || "",
  }));
  const idx = air?.indexes?.[0];
  out.airQuality = idx ? {
    aqi: idx.aqi, category: idx.category, level: idx.level,
    primaryPollutant: idx.primaryPollutant?.name || null,
    advice: idx.health?.advice?.generalPopulation || null,
    pollutants: (air.pollutants || []).map((x) => ({
      name: x.name, value: x.concentration?.value ?? null, unit: x.concentration?.unit || "",
    })),
  } : null;
  out.indices = (indices?.daily || []).map((x) => ({
    name: x.name, category: x.category, level: x.level, text: x.text,
  }));
  return out;
}

async function srcCaiyun(env, lat, lon, locKey) {
  const w = await cachedJSONWithAge("caiyun", `weather168d8:${locKey}`, () =>
    fetchJSON(`https://api.caiyunapp.com/v2.6/${env.CAIYUN_TOKEN}/${lon},${lat}/weather.json?hourlysteps=168&dailysteps=8`));
  const r = w.data.result;
  const out = { hourly: new Map(), daily: new Map(),
    ages: { current: w.ageSec, hourly: w.ageSec, daily: w.ageSec } };
  out.current = {
    source: "彩云", condition: SKY[r.realtime.skycon] || r.realtime.skycon,
    temp: round1(r.realtime.temperature),
    feelsLike: round1(r.realtime.apparent_temperature),
    humidity: r.realtime.humidity != null ? Math.round(r.realtime.humidity * 100) : null,
    windKmh: r.realtime.wind ? Math.round(r.realtime.wind.speed) : null, rainProb: null,
  };
  const sky = {}, tmp = {}, prb = {}, app = {}, hum = {}, wnd = {}, aqiH = {};
  for (const x of r.hourly.apparent_temperature || []) app[hourEpoch(Date.parse(x.datetime))] = x.value;
  for (const x of r.hourly.humidity || []) hum[hourEpoch(Date.parse(x.datetime))] = x.value;
  const wdir = {};
  for (const x of r.hourly.wind || []) { wnd[hourEpoch(Date.parse(x.datetime))] = x.speed; wdir[hourEpoch(Date.parse(x.datetime))] = x.direction; }
  for (const x of r.hourly.air_quality?.aqi || []) aqiH[hourEpoch(Date.parse(x.datetime))] = x.value?.chn ?? x.value;
  for (const x of r.hourly.skycon) sky[hourEpoch(Date.parse(x.datetime))] = x.value;
  for (const x of r.hourly.temperature) tmp[hourEpoch(Date.parse(x.datetime))] = x.value;
  for (const x of r.hourly.precipitation) prb[hourEpoch(Date.parse(x.datetime))] = x.probability;
  for (const t of Object.keys(sky)) {
    out.hourly.set(Number(t), {
      source: "彩云", condition: SKY[sky[t]] || sky[t], temp: round1(tmp[t]),
      feelsLike: round1(app[t]),
      humidity: hum[t] != null ? Math.round(hum[t] * 100) : null,
      windKmh: wnd[t] != null ? Math.round(wnd[t]) : null,
      windDirDegree: wdir[t] ?? null,
      aqi: aqiH[t] != null ? Math.round(aqiH[t]) : null,
      rainProb: prb[t] != null ? Math.round(prb[t]) : null,
    });
  }
  r.daily.skycon.forEach((x, i) => {
    const date = x.date.slice(0, 10);
    out.daily.set(date, {
      source: "彩云", condition: SKY[x.value] || x.value,
      tmax: round1(r.daily.temperature[i].max), tmin: round1(r.daily.temperature[i].min),
      rainProb: r.daily.precipitation[i]?.probability != null
        ? Math.round(r.daily.precipitation[i].probability * 100) : null,
      conditionDay: SKY[r.daily.skycon_08h_20h?.[i]?.value] || null,
      conditionNight: SKY[r.daily.skycon_20h_32h?.[i]?.value] || null,
      aqi: r.daily.air_quality?.aqi?.[i]?.avg?.chn != null ? Math.round(r.daily.air_quality.aqi[i].avg.chn) : null,
    });
  });
  return out;
}

async function srcSeniverse(env, lat, lon, locKey) {
  const base = "https://api.seniverse.com/v3/weather";
  const q = `key=${env.SENIVERSE_KEY}&location=${lat}:${lon}&language=zh-Hans&unit=c`;
  const [nowW, dailyW] = await Promise.all([
    cachedJSONWithAge("seniverse", `now:${locKey}`, () => fetchJSON(`${base}/now.json?${q}`)),
    cachedJSONWithAge("seniverse", `daily:${locKey}`, () => fetchJSON(`${base}/daily.json?${q}&start=0&days=3`)),
  ]);
  const now = nowW.data, daily = dailyW.data;
  const out = { hourly: new Map(), daily: new Map(),
    ages: { current: nowW.ageSec, hourly: null, daily: dailyW.ageSec } };
  const n = now.results[0].now;
  out.current = {
    source: "心知", condition: norm(n.text), temp: round1(parseFloat(n.temperature)),
    feelsLike: null, humidity: null, windKmh: null, rainProb: null,
  };
  for (const d of daily.results[0].daily) {
    out.daily.set(d.date, {
      source: "心知", condition: norm(d.text_day),
      tmax: parseFloat(d.high), tmin: parseFloat(d.low),
      rainProb: d.precip ? Math.round(parseFloat(d.precip) * 100) : 0,
    });
  }
  return out;
}

async function srcOpenMeteo(lat, lon, locKey) {
  const models = MODELS.map(([m]) => m).join(",");
  const url = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}` +
    `&hourly=weather_code,temperature_2m,precipitation_probability,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,pressure_msl,cloud_cover` +
    `&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max,wind_speed_10m_max,wind_gusts_10m_max,wind_direction_10m_dominant` +
    `&timezone=auto&forecast_days=8&past_days=1&timeformat=unixtime&models=${models}`;
  const w = await cachedJSONWithAge("openmeteo", `forecast8w:${locKey}`, () => fetchJSON(url));
  const d = w.data;
  const outs = {};
  for (const [m, name] of MODELS) {
    const out = { hourly: new Map(), daily: new Map(),
      ages: { current: w.ageSec, hourly: w.ageSec, daily: w.ageSec } };
    const h = d.hourly;
    h.time.forEach((t, i) => {
      const code = h[`weather_code_${m}`]?.[i];
      if (code == null) return;
      out.hourly.set(t, {
        source: name, condition: WMO[code] || "未知",
        temp: round1(h[`temperature_2m_${m}`][i]),
        feelsLike: round1(h[`apparent_temperature_${m}`]?.[i]),
        humidity: h[`relative_humidity_2m_${m}`]?.[i] ?? null,
        windKmh: h[`wind_speed_10m_${m}`]?.[i] != null ? Math.round(h[`wind_speed_10m_${m}`][i]) : null,
        windGustKmh: h[`wind_gusts_10m_${m}`]?.[i] != null ? Math.round(h[`wind_gusts_10m_${m}`][i]) : null,
        windDirDegree: h[`wind_direction_10m_${m}`]?.[i] ?? null,
        pressure: h[`pressure_msl_${m}`]?.[i] != null ? Math.round(h[`pressure_msl_${m}`][i]) : null,
        cloudCover: h[`cloud_cover_${m}`]?.[i] ?? null,
        rainProb: h[`precipitation_probability_${m}`]?.[i] ?? null,
      });
    });
    const dy = d.daily, offset = d.utc_offset_seconds || 0;
    dy.time.forEach((t, i) => {
      const code = dy[`weather_code_${m}`]?.[i];
      if (code == null) return;
      const date = new Date((t + offset) * 1000).toISOString().slice(0, 10);
      out.daily.set(date, {
        source: name, condition: WMO[code] || "未知",
        tmax: round1(dy[`temperature_2m_max_${m}`][i]), tmin: round1(dy[`temperature_2m_min_${m}`][i]),
        uvMax: dy[`uv_index_max_${m}`]?.[i] ?? null,
        windMaxKmh: dy[`wind_speed_10m_max_${m}`]?.[i] != null ? Math.round(dy[`wind_speed_10m_max_${m}`][i]) : null,
        windGustMaxKmh: dy[`wind_gusts_10m_max_${m}`]?.[i] != null ? Math.round(dy[`wind_gusts_10m_max_${m}`][i]) : null,
        windDirDegree: dy[`wind_direction_10m_dominant_${m}`]?.[i] ?? null,
        rainProb: dy[`precipitation_probability_max_${m}`]?.[i] ?? null,
      });
    });
    outs[name] = out;
  }
  return { outs, timezone: d.timezone, utcOffsetSeconds: d.utc_offset_seconds };
}

async function srcMET(lat, lon, locKey, utcOffsetSeconds) {
  const w = await cachedJSONWithAge("met", `compact:${locKey}`, () => fetchJSON(
    `https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=${lat}&lon=${lon}`,
    { "User-Agent": "naiwa-weather/1.0 suxiami@muse.ai" }));
  const d = w.data;
  const out = { hourly: new Map(), daily: new Map(),
    ages: { current: w.ageSec, hourly: w.ageSec, daily: w.ageSec } };
  const offset = utcOffsetSeconds ?? 8 * 3600;
  const byDate = {};
  for (const t of d.properties.timeseries) {
    const epoch = Math.floor(Date.parse(t.time) / 1000);
    const det = t.data.instant.details;
    const sym = (t.data.next_1_hours || t.data.next_6_hours || {}).summary?.symbol_code?.split("_")[0];
    if (sym) {
      out.hourly.set(epoch, {
        source: "MET", condition: MET[sym] || sym,
        temp: round1(det.air_temperature), rainProb: null,
        windDirDegree: det.wind_from_direction ?? null,
      });
    }
    const local = new Date((epoch + offset) * 1000);
    const date = local.toISOString().slice(0, 10);
    const bucket = (byDate[date] ||= { temps: [], symbols: [] });
    bucket.temps.push(det.air_temperature);
    const sym6 = t.data.next_6_hours?.summary?.symbol_code?.split("_")[0];
    if (sym6 && local.getUTCHours() >= 6 && local.getUTCHours() <= 18) bucket.symbols.push(sym6);
    if (!out.current) {
      out.current = {
        source: "MET", condition: sym ? (MET[sym] || sym) : "未知",
        temp: round1(det.air_temperature), feelsLike: null,
        humidity: det.relative_humidity != null ? Math.round(det.relative_humidity) : null,
        windKmh: det.wind_speed != null ? Math.round(det.wind_speed * 3.6) : null, rainProb: null,
      };
    }
  }
  for (const [date, b] of Object.entries(byDate)) {
    const mode = b.symbols.sort((a, c) =>
      b.symbols.filter((x) => x === c).length - b.symbols.filter((x) => x === a).length)[0];
    out.daily.set(date, {
      source: "MET", condition: mode ? (MET[mode] || mode) : "未知",
      tmax: round1(Math.max(...b.temps)), tmin: round1(Math.min(...b.temps)), rainProb: null,
    });
  }
  return out;
}

// 高德天气 (官方: 个人认证天气预报月配额 5000 次, 免费月配额自认证起 1 年;
// 实况每小时更新多次/预报每天 3 次, 以 reporttime 为准)。无 AMAP_KEY 时跳过。
// 1 小时缓存: 单地点约 720 次/月, 远低于 5000。逆地理编码拿 adcode 长缓存。
async function srcAmap(env, lat, lon, locKey) {
  const geo = await cachedJSON("archive", `amap-adcode:${locKey}`, () =>
    fetchJSON(`https://restapi.amap.com/v3/geocode/regeo?location=${lon},${lat}&key=${env.AMAP_KEY}&extensions=base`));
  const adcode = geo.regeocode?.addressComponent?.adcode;
  if (!adcode) throw new Error("amap no adcode");
  const [live, fc] = await Promise.all([
    cachedJSON("amap", `live:${adcode}`, () =>
      fetchJSON(`https://restapi.amap.com/v3/weather/weatherInfo?city=${adcode}&key=${env.AMAP_KEY}&extensions=base`)),
    cachedJSON("amap", `fc:${adcode}`, () =>
      fetchJSON(`https://restapi.amap.com/v3/weather/weatherInfo?city=${adcode}&key=${env.AMAP_KEY}&extensions=all`)),
  ]);
  if (live.status !== "1" || fc.status !== "1") throw new Error(`amap ${live.info || fc.info || "error"}`);
  const out = { hourly: new Map(), daily: new Map() };
  const l = live.lives?.[0];
  if (l) out.current = {
    source: "高德", condition: norm(l.weather), temp: round1(parseFloat(l.temperature)),
    feelsLike: null, humidity: l.humidity != null ? parseInt(l.humidity) : null,
    windKmh: null, rainProb: null,
    observedAt: l.reporttime ? Math.floor(Date.parse(l.reporttime.replace(" ", "T") + "+08:00") / 1000) : null,
  };
  for (const c of fc.forecasts?.[0]?.casts || []) {
    out.daily.set(c.date, {
      source: "高德", condition: norm(c.dayweather),
      conditionDay: norm(c.dayweather), conditionNight: norm(c.nightweather),
      tmax: parseFloat(c.daytemp), tmin: parseFloat(c.nighttemp), rainProb: null,
    });
  }
  return out;
}

// 百度地图天气 (官方文档: /weather/v1/ location 经纬度 wgs84, data_type=all
// 含实况/逐日/逐小时; 个人开发者配额以控制台为准)。无 BAIDU_AK 时跳过, 1 小时缓存。
async function srcBaidu(env, lat, lon, locKey) {
  const d = await cachedJSON("baidu", `all:${locKey}`, () =>
    fetchJSON(`https://api.map.baidu.com/weather/v1/?location=${lon},${lat}&data_type=all&ak=${env.BAIDU_AK}&coordtype=wgs84&output=json`));
  if (d.status !== 0) throw new Error(`baidu ${d.message || d.status}`);
  const r = d.result || {};
  const out = { hourly: new Map(), daily: new Map() };
  if (r.now) out.current = {
    source: "百度", condition: norm(r.now.text), temp: round1(r.now.temp),
    feelsLike: r.now.feels_like != null && r.now.feels_like !== 999999 ? round1(r.now.feels_like) : null,
    humidity: r.now.rh != null && r.now.rh !== 999999 ? r.now.rh : null,
    windKmh: null, rainProb: null, observedAt: null,
  };
  for (const h of r.forecast_hours || []) {
    const t = hourEpoch(Date.parse((h.data_time || "").replace(" ", "T") + "+08:00"));
    if (!isNaN(t)) out.hourly.set(t, {
      source: "百度", condition: norm(h.text), temp: round1(h.temp_fc),
      rainProb: h.pop != null ? Math.round(h.pop) : null,
    });
  }
  for (const f of r.forecasts || []) {
    if (!f.date) continue;
    out.daily.set(f.date, {
      source: "百度", condition: norm(f.text_day),
      conditionDay: norm(f.text_day), conditionNight: norm(f.text_night),
      tmax: f.high, tmin: f.low, rainProb: null,
    });
  }
  return out;
}

// 中央气象台气象站实况 (nmc.cn 公开接口, 非官方开放 API):
// GET /rest/weather?stationid=站码, real.publish_time 为观测时间,
// 实际滞后约半小时以上, 按 publish_time 做时效衰减, 界面标注观测时间。
// 站表: 福建地级市 + 龙岩各县 (站码取自 /rest/province/AFJ 省站表,
// 坐标为县市中心近似), 扩展全国时按省站表补站码+坐标即可。
// 保守缓存 30 分钟; 最近站超过 150km 或接口失败直接降级, 不影响其他源。
const NMC_STATIONS = [
  ["AVWuS", "龙岩", 25.08, 117.02], ["VDGUO", "长汀", 25.83, 116.36],
  ["AFZJN", "连城", 25.71, 116.75], ["mszvd", "上杭", 25.05, 116.42],
  ["eimDh", "武平", 25.09, 116.10], ["XmdVI", "永定", 24.72, 116.73],
  ["LayTz", "漳平", 25.29, 117.42], ["gDCDS", "厦门", 24.48, 118.09],
  ["SCyJf", "漳州", 24.51, 117.65], ["MGECZ", "泉州", 24.87, 118.68],
  ["CZiRH", "三明", 26.26, 117.64], ["XbBQN", "莆田", 25.43, 119.01],
  ["djeOy", "福州", 26.08, 119.30], ["CGyTI", "南平", 26.64, 118.18],
  ["uKfig", "宁德", 26.67, 119.55],
];
function distKm(lat1, lon1, lat2, lon2) {
  const r = Math.PI / 180;
  const a = Math.sin((lat2 - lat1) * r / 2) ** 2 +
    Math.cos(lat1 * r) * Math.cos(lat2 * r) * Math.sin((lon2 - lon1) * r / 2) ** 2;
  return 12742 * Math.asin(Math.sqrt(a));
}
async function srcNMC(lat, lon) {
  let best = null, bestKm = Infinity;
  for (const st of NMC_STATIONS) {
    const km = distKm(lat, lon, st[2], st[3]);
    if (km < bestKm) { bestKm = km; best = st; }
  }
  if (!best || bestKm > 150) throw new Error("nmc no station nearby");
  const [code, city] = best;
  const d = await cachedJSON("nmc", `station:${code}`, () => fetchJSON(
    `http://www.nmc.cn/rest/weather?stationid=${code}`,
    { "User-Agent": "naiwa-weather/1.0 suxiami@muse.ai" }));
  const real = d?.data?.real;
  const w = real?.weather;
  if (!real || !w || w.temperature == null || w.temperature >= 9999) {
    throw new Error("nmc no real data");
  }
  const label = `中央气象台·${city}站`;
  // publish_time 是北京时间 "2026-12-22 10:10", 转 epoch 算年龄衰减
  const observedAt = real.publish_time
    ? Math.floor(Date.parse(real.publish_time.replace(" ", "T") + "+08:00") / 1000) : null;
  const ageSec = observedAt != null
    ? Math.max(0, Date.now() / 1000 - observedAt) : null;
  const clean = (v) => (v == null || v >= 9999) ? null : v;
  const out = { hourly: new Map(), daily: new Map(),
    ages: { current: ageSec, hourly: null, daily: null } };
  out.current = {
    source: label,
    // 站实况状况常为 "-", 无状况时不参与状况投票, 只进温度
    condition: (w.info && w.info !== "-" && w.info !== "9999") ? norm(w.info) : null,
    temp: round1(w.temperature),
    feelsLike: clean(w.feelst) != null ? round1(w.feelst) : null,
    humidity: clean(w.humidity) != null ? Math.round(w.humidity) : null,
    windKmh: clean(real.wind?.speed) != null ? Math.round(real.wind.speed * 3.6) : null,
    rainProb: null,
    observedAt,
  };
  return out;
}

// 风向圆平均（0/360 接缝不能直接算术平均）
function meanDirection(degs) {
  const vals = degs.filter((x) => x != null);
  if (!vals.length) return null;
  let x = 0, y = 0;
  for (const d of vals) { const r = d * Math.PI / 180; x += Math.cos(r); y += Math.sin(r); }
  if (x === 0 && y === 0) return null;
  return Math.round((Math.atan2(y, x) * 180 / Math.PI + 360) % 360);
}

// ---------- 聚合 ----------
async function buildWeather(env, lat, lon) {
  const locKey = `${lat.toFixed(2)},${lon.toFixed(2)}`;
  const status = [];
  const settled = await Promise.allSettled([
    srcQweather(env, lat, lon, locKey),
    srcCaiyun(env, lat, lon, locKey),
    srcSeniverse(env, lat, lon, locKey),
    srcOpenMeteo(lat, lon, locKey),
  ]);
  const perSource = {};
  let timezone = "Asia/Shanghai", utcOffsetSeconds = 8 * 3600;
  const names = ["和风", "彩云", "心知"];
  settled.forEach((r, i) => {
    if (i < 3) {
      if (r.status === "fulfilled") { perSource[names[i]] = r.value; status.push({ source: names[i], ok: true }); }
      else status.push({ source: names[i], ok: false, error: String(r.reason).slice(0, 80) });
    } else if (r.status === "fulfilled") {
      timezone = r.value.timezone || timezone;
      utcOffsetSeconds = r.value.utcOffsetSeconds ?? utcOffsetSeconds;
      for (const [name, out] of Object.entries(r.value.outs)) {
        perSource[name] = out; status.push({ source: name, ok: true });
      }
    } else {
      for (const [, name] of MODELS) status.push({ source: name, ok: false, error: String(r.reason).slice(0, 80) });
    }
  });
  try {
    perSource["MET"] = await srcMET(lat, lon, locKey, utcOffsetSeconds);
    status.push({ source: "MET", ok: true });
  } catch (e) {
    status.push({ source: "MET", ok: false, error: String(e).slice(0, 80) });
  }
  // 可选源: 配了 Key 才参与, 没配不报错也不占状态栏
  for (const [key, name, fn] of [["AMAP_KEY", "高德", srcAmap], ["BAIDU_AK", "百度", srcBaidu]]) {
    if (!env[key]) continue;
    try {
      perSource[name] = await fn(env, lat, lon, locKey);
      status.push({ source: name, ok: true });
    } catch (e) {
      status.push({ source: name, ok: false, error: String(e).slice(0, 80) });
    }
  }
  try {
    const nmc = await srcNMC(lat, lon);
    perSource[nmc.current.source] = nmc;
    status.push({ source: nmc.current.source, ok: true });
  } catch (e) {
    status.push({ source: "中央气象台", ok: false, error: String(e).slice(0, 80) });
  }
  sortSources(status);

  const sources = Object.values(perSource);
  // 时效衰减系数: 按每源数据年龄 (缓存年龄/站观测年龄) 算
  const factorOf = (kind) => (r) =>
    freshFactor(perSource[r.source]?.ages?.[kind]);
  // 当前
  const curRows = sortSources(sources.map((s) => s.current).filter(Boolean));
  const curVote = vote(curRows);
  // 实况温度: 每源先按数据年龄时效衰减 (越旧越向中位数收缩,
  // 中央气象台站按观测时间 publish_time 算年龄, 旧实况不冒充当前,
  // 和更新的源冲突时新数据影响更大); MET 实况常虚高 (可达 4°)
  // 额外只留 20% 偏差。状况投票和各源明细仍用原值。
  const currentTemps = shrinkTemps(curRows, (r) => r.temp,
    (r) => factorOf("current")(r) * (r.source === "MET" ? 0.2 : 1));
  const current = {
    condition: curVote.condition, votes: curVote.votes, voteDetail: curVote.voteDetail,
    temp: round1(median(currentTemps)),
    feelsLike: round1(median(curRows.map((r) => r.feelsLike))),
    humidity: median(curRows.map((r) => r.humidity)) != null
      ? Math.round(median(curRows.map((r) => r.humidity))) : null,
    windKmh: median(curRows.map((r) => r.windKmh)) != null
      ? Math.round(median(curRows.map((r) => r.windKmh))) : null,
    sources: curRows.map(({ source, condition, temp, rainProb, observedAt }) =>
      ({ source, condition, temp, rainProb, observedAt: observedAt ?? null })),
  };
  // 逐小时: 当前整点起 168 小时 (7 天)。各源同一次请求改参数, 调用次数不变:
  // 和风 hours=168 (官方上限 240), 彩云 hourlysteps=168 (上限 360, 超套餐自动截断),
  // Open-Meteo forecast_days=8 (五模型预报时长都 ≥7.5 天), MET 约 60 小时后 6 小时步长自然稀疏,
  // 心知免费版无逐小时不参与。越往后参与投票的源越少, 置信度时效衰减如实反映。
  const startHour = Math.floor(Date.now() / 3600000) * 3600;
  const hourly = [];
  for (let i = 0; i < 168; i++) {
    const t = startHour + i * 3600;
    const rows = sortSources(sources.map((s) => s.hourly.get(t)).filter(Boolean));
    if (!rows.length) continue;
    const v = vote(rows);
    const temps = rows.map((r) => r.temp).filter((x) => x != null);
    const probs = rows.map((r) => r.rainProb).filter((x) => x != null);
    hourly.push({
      time: t, condition: v.condition, votes: v.votes, voteDetail: v.voteDetail,
      temp: round1(median(shrinkTemps(rows, (r) => r.temp, factorOf("hourly")))),
      tempRange: temps.length ? [round1(Math.min(...temps)), round1(Math.max(...temps))] : null,
      rainProb: probs.length ? Math.round(median(probs)) : null,
      rainProbMax: probs.length ? Math.max(...probs) : null,
      feelsLike: round1(median(rows.map((r) => r.feelsLike))),
      humidity: median(rows.map((r) => r.humidity)) != null ? Math.round(median(rows.map((r) => r.humidity))) : null,
      windKmh: median(rows.map((r) => r.windKmh)) != null ? Math.round(median(rows.map((r) => r.windKmh))) : null,
      windGustKmh: median(rows.map((r) => r.windGustKmh)) != null ? Math.round(median(rows.map((r) => r.windGustKmh))) : null,
      windDirDegree: meanDirection(rows.map((r) => r.windDirDegree)),
      uvIndex: round1(median(rows.map((r) => r.uvIndex))),
      pressure: median(rows.map((r) => r.pressure)) != null ? Math.round(median(rows.map((r) => r.pressure))) : null,
      cloudCover: median(rows.map((r) => r.cloudCover)) != null ? Math.round(median(rows.map((r) => r.cloudCover))) : null,
      aqi: median(rows.map((r) => r.aqi)) != null ? Math.round(median(rows.map((r) => r.aqi))) : null,
      sources: rows.map(({ feelsLike, humidity, windKmh, windGustKmh, windDirDegree, uvIndex, pressure, cloudCover, aqi, ...rest }) => rest),
    });
  }
  // 逐日: 今天起 8 天 (当地日期)。168 小时从当前整点起跨 8 个日历日,
  // 天卡补第 8 张两边才同时到底; 同批请求改天数参数 (和风 days=8 官方 1-30,
  // 彩云 dailysteps=8 官方 1-16 超套餐自动截断, Open-Meteo forecast_days=8 已有),
  // 调用次数零新增。第 8 天心知 (免费 3 天) 等源缺席, 投票源数如实减少。
  const todayLocal = new Date(Date.now() + utcOffsetSeconds * 1000);
  const daily = [];
  for (let i = 0; i < 8; i++) {
    const date = new Date(todayLocal.getTime() + i * 86400000).toISOString().slice(0, 10);
    const rows = sortSources(sources.map((s) => s.daily.get(date)).filter(Boolean));
    if (!rows.length) continue;
    const v = vote(rows);
    const probs = rows.map((r) => r.rainProb).filter((x) => x != null);
    daily.push({
      date, condition: v.condition, votes: v.votes, voteDetail: v.voteDetail,
      tmax: round1(median(shrinkTemps(rows, (r) => r.tmax, factorOf("daily")))),
      tmin: round1(median(shrinkTemps(rows, (r) => r.tmin, factorOf("daily")))),
      rainProb: probs.length ? Math.round(median(probs)) : null,
      sunrise: rows.find((r) => r.sunrise)?.sunrise || null,
      sunset: rows.find((r) => r.sunset)?.sunset || null,
      moonrise: rows.find((r) => r.moonrise)?.moonrise || null,
      moonset: rows.find((r) => r.moonset)?.moonset || null,
      moonPhase: rows.find((r) => r.moonPhase)?.moonPhase || null,
      uvMax: round1(median(rows.map((r) => r.uvMax))),
      conditionDay: vote(rows.map((r) => ({ condition: r.conditionDay })).filter((r) => r.condition)).condition,
      conditionNight: vote(rows.map((r) => ({ condition: r.conditionNight })).filter((r) => r.condition)).condition,
      aqi: median(rows.map((r) => r.aqi)) != null ? Math.round(median(rows.map((r) => r.aqi))) : null,
      windMaxKmh: median(rows.map((r) => r.windMaxKmh)) != null ? Math.round(median(rows.map((r) => r.windMaxKmh))) : null,
      windGustMaxKmh: median(rows.map((r) => r.windGustMaxKmh)) != null ? Math.round(median(rows.map((r) => r.windGustMaxKmh))) : null,
      windDirDegree: meanDirection(rows.map((r) => r.windDirDegree)),
      sources: rows.map(({ sunrise, sunset, moonrise, moonset, moonPhase, uvMax, conditionDay, conditionNight, aqi, windMaxKmh, windGustMaxKmh, windDirDegree, ...rest }) => rest),
    });
  }
  // 昨天（Open-Meteo past_days=1 同一请求带回，零新增调用）：降温提醒/温差对比用
  const yDate = new Date(todayLocal.getTime() - 86400000).toISOString().slice(0, 10);
  const yRows = sortSources(sources.map((s) => s.daily.get(yDate)).filter(Boolean));
  const yesterday = yRows.length ? {
    date: yDate, condition: vote(yRows).condition,
    tmax: round1(median(yRows.map((r) => r.tmax))),
    tmin: round1(median(yRows.map((r) => r.tmin))),
  } : null;
  // 昨天逐小时温度（同小时温差用）
  const yesterdayHourly = [];
  for (let i = 0; i < 24; i++) {
    const t = startHour - 86400 + i * 3600;
    const rows = sources.map((s) => s.hourly.get(t)).filter(Boolean);
    const temp = round1(median(rows.map((r) => r.temp)));
    if (temp != null) yesterdayHourly.push({ time: t, temp });
  }
  return {
    updatedAt: new Date().toISOString(), timezone, utcOffsetSeconds, yesterday, yesterdayHourly,
    location: { lat, lon }, current, hourly, daily,
    warnings: perSource["和风"]?.warnings || [],
    minutelySummary: perSource["和风"]?.minutelySummary || null,
    minutely: perSource["和风"]?.minutely || [],
    extras: perSource["和风"]?.extras || null,
    airQuality: perSource["和风"]?.airQuality || null,
    indices: perSource["和风"]?.indices || [],
    sourceStatus: status,
  };
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/health") {
      return Response.json({ ok: true });
    }
    if (url.pathname === "/geocode") {
      if (!env.API_TOKEN || request.headers.get("X-Api-Token") !== env.API_TOKEN) {
        return Response.json({ error: "unauthorized" }, { status: 401 });
      }
      const q = (url.searchParams.get("q") || "").trim();
      if (!q) return Response.json({ results: [] });
      try {
        const d = await cachedJSON("openmeteo", `geo:${q.toLowerCase()}`, () =>
          fetchJSON(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(q)}&count=8&language=zh&format=json`));
        return Response.json({ results: (d.results || []).map((r) => ({
          name: r.name, admin1: r.admin1 || "", country: r.country || "",
          lat: r.latitude, lon: r.longitude, timezone: r.timezone || "",
        })) });
      } catch (e) {
        return Response.json({ error: String(e).slice(0, 200) }, { status: 502 });
      }
    }
    if (url.pathname === "/history") {
      if (!env.API_TOKEN || request.headers.get("X-Api-Token") !== env.API_TOKEN) {
        return Response.json({ error: "unauthorized" }, { status: 401 });
      }
      const lat = parseFloat(url.searchParams.get("lat"));
      const lon = parseFloat(url.searchParams.get("lon"));
      if (isNaN(lat) || isNaN(lon)) return Response.json({ error: "bad lat/lon" }, { status: 400 });
      try {
        // Open-Meteo archive 免费接口，30 天长缓存，每地点每月至多 1 次
        const locKey = `${lat.toFixed(2)},${lon.toFixed(2)}`;
        const end = new Date(Date.now() - 7 * 86400000);
        const start = new Date(end.getTime() - 364 * 86400000);
        const fmt = (d) => d.toISOString().slice(0, 10);
        const d = await cachedJSON("archive", `monthly:${locKey}`, () => fetchJSON(
          `https://archive-api.open-meteo.com/v1/archive?latitude=${lat}&longitude=${lon}` +
          `&start_date=${fmt(start)}&end_date=${fmt(end)}&daily=temperature_2m_mean,temperature_2m_max,temperature_2m_min&timezone=auto`));
        const byMonth = {};
        (d.daily?.time || []).forEach((date, i) => {
          const m = date.slice(0, 7);
          (byMonth[m] ||= []).push(i);
        });
        const months = Object.entries(byMonth).sort().map(([month, idxs]) => ({
          month,
          mean: round1(median(idxs.map((i) => d.daily.temperature_2m_mean[i]))),
          tmax: round1(median(idxs.map((i) => d.daily.temperature_2m_max[i]))),
          tmin: round1(median(idxs.map((i) => d.daily.temperature_2m_min[i]))),
        }));
        return Response.json({ months });
      } catch (e) {
        return Response.json({ error: String(e).slice(0, 200) }, { status: 502 });
      }
    }
    if (url.pathname !== "/weather") {
      return Response.json({ error: "not found" }, { status: 404 });
    }
    if (!env.API_TOKEN || request.headers.get("X-Api-Token") !== env.API_TOKEN) {
      return Response.json({ error: "unauthorized" }, { status: 401 });
    }
    const lat = parseFloat(url.searchParams.get("lat"));
    const lon = parseFloat(url.searchParams.get("lon"));
    if (isNaN(lat) || isNaN(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) {
      return Response.json({ error: "bad lat/lon" }, { status: 400 });
    }
    try {
      return Response.json(await buildWeather(env, lat, lon));
    } catch (e) {
      return Response.json({ error: String(e).slice(0, 200) }, { status: 502 });
    }
  },
};
