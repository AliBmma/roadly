# Roadly: Waze-style navigation for Android (Flutter + Mapbox)

Roadly is a starting codebase for a community-powered navigation app:

- **Live map** using Mapbox Standard 3D, with night mode after 6 pm and a GPS location puck
- **Search** for places and addresses ("Where to?"). You can also **long-press the map** to drop a destination
- **Traffic-aware routing** with Mapbox `driving-traffic`. You get up to 3 route options, and the route line is coloured by live congestion
- **Turn-by-turn navigation**: maneuver banner, "then" hint, distance and arrival time (ETA), spoken voice prompts, and a camera that follows you
- **Automatic rerouting** when you leave the route. A **faster-route check** runs every 2 minutes and switches if it saves at least 90 seconds
- **Speedometer** showing the road's speed limit. It turns red when you are speeding
- **Community reports**: traffic jams, police, accidents, hazards, road closures and speed cameras
  - Drivers see reports live on the map (Supabase realtime)
  - A spoken alert plays about 600 m before a report on your route
  - After you pass a report, the app asks "Still there?" (thumbs up or down)
  - Reports expire on their own (30 min to 30 days, depending on type). Thumbs-down votes remove fake ones

## 1. Get your keys

| Key | Where | Free tier |
|---|---|---|
| `MAPBOX_TOKEN` | mapbox.com → Account → Tokens → copy the **public** token (`pk.…`) | 25k map loads + 100k directions per month |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | supabase.com → New project → Project Settings → API | free project |

Supabase is optional. Without it, reports stay on your own phone.

## 2. Create the reports database (optional)

Supabase → **SQL Editor** → paste `supabase/schema.sql` → **Run**.

## 3. Build the APK on GitHub

1. Create a new GitHub repo and push this folder to it.
2. Go to repo **Settings → Secrets and variables → Actions → New repository secret** and add:
   `MAPBOX_TOKEN` (plus `SUPABASE_URL` and `SUPABASE_ANON_KEY` if you use reports).
3. Open the **Actions** tab → **Build APK** → **Run workflow** (pushes to `main` also run it).
4. When it finishes, download **roadly-apk** from the run page, unzip it and install `app-release.apk` on your phone.

On its first run, the workflow creates the `android/` folder with `flutter create` and then runs
`tool/patch_android.py`. That script adds the location and internet permissions, the text-to-speech query and minSdk 24.

## Build locally (optional)

```bash
flutter create --platforms=android --org com.aicelliq --project-name roadly .
python3 tool/patch_android.py
flutter run --dart-define=MAPBOX_TOKEN=pk.xxx \
            --dart-define=SUPABASE_URL=https://xxx.supabase.co \
            --dart-define=SUPABASE_ANON_KEY=eyJ...
```

Add `--dart-define=NAV_LANGUAGE=ar` to get Arabic voice and instructions.

## Code map

```
lib/
  main.dart                     app start, Mapbox + Supabase init
  config.dart                   keys and tuning (off-route distance, alert distance…)
  screens/map_screen.dart       the whole driving UI and state
  services/directions_service   Mapbox Directions (traffic, voice, banners, speed limits)
  services/navigation_engine    map-matching, step tracking, voice triggers, off-route
  services/reports_service      community reports (Supabase realtime or local)
  services/search_service       Search Box + Geocoding
  services/voice_service        text-to-speech
  widgets/                      banner, ETA bar, speedometer, sheets
supabase/schema.sql             reports table, security rules, voting function
```

## Next steps toward full Waze

- Keep navigating when the screen is off: add an Android foreground service for location
- Collect drivers' speeds and send them to your backend, so your app builds its own live traffic
- User accounts, points and friends' ETA sharing (Supabase Auth)
- Android Auto, and an iOS build (Flutter already supports it)
- Offline maps (Mapbox offline regions)

The name "Roadly" is a placeholder. Change it in `pubspec.yaml`, in `tool/patch_android.py` (the app label) and in `main.dart`.
