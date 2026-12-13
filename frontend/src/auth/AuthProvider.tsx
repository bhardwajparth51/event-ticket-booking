import { useCallback, useMemo, useRef, useState, type ReactNode } from "react";
import { createApiClient } from "../api/client";
import type { LoginPayload, RegisterPayload } from "../types/api";
import {
  AuthContext,
  clearStoredSession,
  loadStoredSession,
  saveStoredSession,
  type StoredSession
} from "./session";

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<StoredSession | null>(() => loadStoredSession());
  const [sessionNotice, setSessionNotice] = useState<string | null>(null);
  const tokenRef = useRef<string | null>(session?.token ?? null);

  const persistSession = useCallback((nextSession: StoredSession | null) => {
    tokenRef.current = nextSession?.token ?? null;
    setSession(nextSession);

    if (nextSession) {
      saveStoredSession(nextSession);
    } else {
      clearStoredSession();
    }
  }, []);

  const handleUnauthorized = useCallback(() => {
    persistSession(null);
    setSessionNotice("Your session expired or is invalid. Please sign in again.");
  }, [persistSession]);

  const api = useMemo(
    () =>
      createApiClient({
        getToken: () => tokenRef.current,
        onUnauthorized: handleUnauthorized
      }),
    [handleUnauthorized]
  );

  const login = useCallback(
    async (payload: LoginPayload) => {
      const response = await api.login(payload);
      setSessionNotice(null);
      persistSession({ token: response.token, user: response.user });
    },
    [api, persistSession]
  );

  const register = useCallback(
    async (payload: RegisterPayload) => {
      await api.register(payload);
    },
    [api]
  );

  const logout = useCallback(() => {
    setSessionNotice(null);
    persistSession(null);
  }, [persistSession]);

  const clearSessionNotice = useCallback(() => {
    setSessionNotice(null);
  }, []);

  const value = useMemo(
    () => ({
      user: session?.user ?? null,
      isAuthenticated: Boolean(session),
      sessionNotice,
      clearSessionNotice,
      api,
      login,
      register,
      logout
    }),
    [api, clearSessionNotice, login, logout, register, session, sessionNotice]
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}
