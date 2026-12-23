// Immich workflow step that changes an asset's time zone. ZONES is prepended at
// build time by zones.py, since the plugin runtime has no time zone data.
//
// Immich only re-imports a plugin when manifest.json changes: bump its
// "version" whenever this file is edited.

const MINUTE = 60 * 1000;
const DAY = 24 * 60 * MINUTE;

function parseZone(name) {
  if (Object.prototype.hasOwnProperty.call(ZONES.names, name)) {
    const [transitions, offsets] = ZONES.data[ZONES.names[name]];
    return (time) => {
      const next = transitions.findIndex((transition) => time < transition * 1000);
      return offsets[next === -1 ? transitions.length : next];
    };
  }

  const match = /^(?:UTC|GMT)?([+-])(\d{1,2})(?::?(\d{2}))?$/i.exec(name);
  if (match) {
    const minutes = Number(match[2]) * 60 + Number(match[3] || 0);
    const offset = match[1] === '-' ? -minutes : minutes;
    return () => offset;
  }

  throw new Error(`Unknown time zone: ${name}`);
}

function fromClockTime(clock, zone) {
  const before = zone(clock - DAY);
  const after = zone(clock + DAY);
  for (const offset of [before, after]) {
    const time = clock - offset * MINUTE;
    if (zone(time) === offset) {
      return time;
    }
  }
  return clock - before * MINUTE;
}

function format(time, offset) {
  const pad = (value) => String(value).padStart(2, '0');
  const minutes = Math.abs(offset);
  const suffix = `${offset < 0 ? '-' : '+'}${pad(Math.floor(minutes / 60))}:${pad(minutes % 60)}`;
  return new Date(time + offset * MINUTE).toISOString().replace('Z', suffix);
}

function setTimeZone({ config, data }) {
  const name = ((config && config.timeZone) || '').trim();
  const mode = (config && config.mode) || 'convert';
  if (!name) {
    throw new Error('No time zone configured');
  }
  if (mode !== 'convert' && mode !== 'relabel') {
    throw new Error(`Unknown mode: ${mode}`);
  }
  const target = parseZone(name);

  const exif = data.asset.exifInfo;
  if (!exif || !exif.dateTimeOriginal) {
    return {};
  }

  const time = new Date(exif.dateTimeOriginal).getTime();
  if (Number.isNaN(time)) {
    throw new Error(`Invalid date: ${exif.dateTimeOriginal}`);
  }

  let newTime = time;
  if (mode === 'relabel') {
    const current = parseZone(exif.timeZone || 'UTC');
    newTime = fromClockTime(time + current(time) * MINUTE, target);
  }
  const offset = target(newTime);

  if (exif.timeZone && newTime === time && parseZone(exif.timeZone)(time) === offset) {
    return {};
  }

  return { changes: { asset: { exifInfo: { dateTimeOriginal: format(newTime, offset) } } } };
}

function assetSetTimeZone() {
  Host.outputString(JSON.stringify(setTimeZone(JSON.parse(Host.inputString()))));
}

module.exports = { assetSetTimeZone };
