# Immich workflow plugin that changes the time zone of assets.
{ runCommand, binaryen, extism-cli, extism-js, python3, tzdata }:
runCommand "immich-plugin-timezone"
  {
    nativeBuildInputs = [ binaryen extism-cli extism-js python3 ];
  }
  ''
    export HOME=$TMPDIR
    mkdir -p $out
    cp ${./manifest.json} $out/manifest.json
    python3 ${./zones.py} ${tzdata}/share/zoneinfo > plugin.js
    cat ${./index.js} >> plugin.js
    extism-js plugin.js -i ${./index.d.ts} -o $out/plugin.wasm

    check() {
      zone=null
      if [ -n "$3" ]; then zone='"'$3'"'; fi
      input='{"config":{"mode":"'$1'","timeZone":"'$2'"},"data":{"asset":{"exifInfo":{"timeZone":'$zone',"dateTimeOriginal":"'$4'"}}}}'
      case "$5" in
        unchanged) expected='{}' ;;
        error) expected=error ;;
        *) expected='{"changes":{"asset":{"exifInfo":{"dateTimeOriginal":"'$5'"}}}}' ;;
      esac
      actual=$(extism call $out/plugin.wasm assetSetTimeZone --wasi --input "$input" 2>stderr) || actual=error
      if [ "$actual" != "$expected" ]; then
        echo "$*: expected $expected, got $actual" >&2
        cat stderr >&2
        exit 1
      fi
      echo "ok: $*"
    }

    toronto=America/Toronto

    check convert $toronto UTC+0 2026-12-23T04:09:00+00:00 2026-12-22T23:09:00.000-05:00
    check convert $toronto "" 2026-12-23T04:09:00+00:00 2026-12-22T23:09:00.000-05:00
    check convert $toronto UTC 2026-07-01T03:30:00.123456+00:00 2026-06-30T23:30:00.123-04:00
    check convert $toronto Europe/Paris 2026-12-23T04:09:00+00:00 2026-12-22T23:09:00.000-05:00
    check convert Asia/Kolkata "" 2026-12-23T04:09:00+00:00 2026-12-23T09:39:00.000+05:30
    check convert UTC-5 "" 2026-12-23T04:09:00+00:00 2026-12-22T23:09:00.000-05:00
    check convert $toronto "" 2026-12-22T23:09:00-05:00 2026-12-22T23:09:00.000-05:00
    check convert $toronto "" 2026-03-08T06:59:59+00:00 2026-03-08T01:59:59.000-05:00
    check convert $toronto "" 2026-03-08T07:00:00+00:00 2026-03-08T03:00:00.000-04:00
    check convert $toronto "" 2026-11-01T05:59:59+00:00 2026-11-01T01:59:59.000-04:00
    check convert $toronto "" 2026-11-01T06:00:00+00:00 2026-11-01T01:00:00.000-05:00
    check convert $toronto "" 2006-03-20T12:00:00+00:00 2006-03-20T07:00:00.000-05:00

    check relabel $toronto UTC+0 2026-12-23T04:09:00+00:00 2026-12-23T04:09:00.000-05:00
    check relabel $toronto "" 2026-07-01T03:30:00+00:00 2026-07-01T03:30:00.000-04:00
    check relabel $toronto Europe/Paris 2026-12-23T04:09:00+00:00 2026-12-23T05:09:00.000-05:00
    check relabel $toronto UTC+5:30 2026-12-23T04:09:00+00:00 2026-12-23T09:39:00.000-05:00
    check relabel $toronto "" 2026-11-01T01:30:00+00:00 2026-11-01T01:30:00.000-04:00
    check relabel $toronto "" 2026-03-08T02:30:00+00:00 2026-03-08T03:30:00.000-04:00

    check convert $toronto UTC-5 2026-12-23T04:09:00+00:00 unchanged
    check relabel $toronto UTC-5 2026-12-23T04:09:00+00:00 unchanged
    check convert $toronto $toronto 2026-12-23T04:09:00+00:00 unchanged

    check convert Toronto "" 2026-12-23T04:09:00+00:00 error
    check convert "" "" 2026-12-23T04:09:00+00:00 error
    check shift $toronto "" 2026-12-23T04:09:00+00:00 error
  ''
