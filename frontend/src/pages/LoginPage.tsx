import { useState, type FormEvent } from "react";
import { Link, Navigate, useLocation, useNavigate } from "react-router-dom";
import { ApiError } from "../api/client";
import { useAuth } from "../auth/session";

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

interface LoginLocationState {
  from?: string;
  successMessage?: string;
}

export function LoginPage() {
  const { isAuthenticated, login, sessionNotice, clearSessionNotice } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const locationState = (location.state as LoginLocationState | null) ?? null;
  const redirectTarget =
    locationState?.from && locationState.from !== "/login" && locationState.from !== "/register"
      ? locationState.from
      : "/";

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  if (isAuthenticated) {
    return <Navigate to={redirectTarget} replace />;
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    clearSessionNotice();
    setError(null);

    const trimmedEmail = email.trim();
    if (!EMAIL_PATTERN.test(trimmedEmail)) {
      setError("Please enter a valid email address.");
      return;
    }
    if (!password) {
      setError("Password is required.");
      return;
    }

    setSubmitting(true);
    try {
      await login({ email: trimmedEmail, password });
      navigate(redirectTarget, { replace: true });
    } catch (err: unknown) {
      setError(err instanceof ApiError ? err.message : "Unable to sign in. Please try again.");
    } finally {
      setSubmitting(false);
    }
  }

  const displayedError = error ?? sessionNotice;
  const successMessage = displayedError ? null : locationState?.successMessage;

  return (
    <section className="motion-rise mx-auto max-w-md rounded-card border border-divider bg-surface p-6">
      <h1 className="font-display text-section-heading text-ink">Sign in</h1>
      <p className="mt-1 text-meta text-muted">
        Sign in to book tickets and see your bookings.
      </p>

      {successMessage && (
        <div
          role="status"
          className="motion-fade mt-4 rounded-control border border-success/25 bg-success/5 px-4 py-3 text-meta text-success"
        >
          {successMessage}
        </div>
      )}

      {displayedError && (
        <div
          id="login-error"
          role="alert"
          className="motion-fade mt-4 rounded-control border border-danger/25 bg-danger/5 px-4 py-3 text-meta text-danger"
        >
          {displayedError}
        </div>
      )}

      <form onSubmit={handleSubmit} className="mt-5 space-y-4" noValidate>
        <div>
          <label htmlFor="login-email" className="block text-label text-ink">
            Email
          </label>
          <input
            id="login-email"
            name="email"
            type="email"
            autoComplete="email"
            required
            aria-describedby={displayedError ? "login-error" : undefined}
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
          />
        </div>

        <div>
          <label htmlFor="login-password" className="block text-label text-ink">
            Password
          </label>
          <input
            id="login-password"
            name="password"
            type="password"
            autoComplete="current-password"
            required
            aria-describedby={displayedError ? "login-error" : undefined}
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
          />
        </div>

        <button
          type="submit"
          disabled={submitting}
          className="inline-flex min-h-[44px] w-full items-center justify-center rounded-control bg-primary px-4 py-2 text-label text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60"
        >
          {submitting && <span aria-hidden="true" className="motion-spinner" />}
          {submitting ? "Signing in..." : "Sign in"}
        </button>
      </form>

      <p className="mt-4 text-center text-meta text-muted">
        Need an account?{" "}
        <Link
          to="/register"
          state={{ from: redirectTarget !== "/" ? redirectTarget : undefined }}
          className="font-medium text-primary hover:text-primary-hover"
        >
          Create account
        </Link>
      </p>
    </section>
  );
}
