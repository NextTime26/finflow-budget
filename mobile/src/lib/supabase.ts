import { createClient } from '@supabase/supabase-js';
import AsyncStorage from '@react-native-async-storage/async-storage';

// Supabase publishable key is intended for client apps; row-level security protects user data.
const url = process.env.EXPO_PUBLIC_SUPABASE_URL || 'https://yqhetpbuucyorsfbqkte.supabase.co';
const key = process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY || 'sb_publishable_VbdP9Om3o2UAyUhyrF93ZA_BY58WWff';

export const supabase = createClient(url, key, {
  auth: {
    storage: AsyncStorage,
    autoRefreshToken: true,
    persistSession: true,
    detectSessionInUrl: false,
  },
});
