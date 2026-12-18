# FinFlow Native iOS

Native React Native / Expo app. This folder is the iOS-first mobile client; the existing web/PWA app remains untouched.

## Setup

1. Copy `.env.example` to `.env` and set the Supabase public URL and publishable key.
2. Run `npm install` then `npx expo start`.
3. For cloud builds, configure EAS after creating the Expo project.

The current screen is a native UI foundation, not yet a complete port of all finance features. Supabase client is prepared; authentication and data screens are migrated in subsequent steps.
