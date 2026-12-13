import { useState, type FormEvent } from "react";
import { Link, Navigate, useLocation, useNavigate } from "react-router-dom";
import { ApiError } from "../api/client";
import { useAuth } from "../auth/session";

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MIN_PASSWORD_LENGTH = 8;

interface RegisterLocationState {
  from?: string;
}

export function RegisterPage() {
  const { isAuthenticated, register } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const locationState = (location.state as RegisterLocationState | null) ?? null;

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [passwordConfirmation, setPasswordConfirmation] = useState("");
  const [errors, setErrors] = useState<string[]>([]);
  const [submitting, setSubmitting] = useState(false);

  if (isAuthenticated) {
    return <Navigate to="/" replace />;
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const validationErrors: string[] = [];
    const trimmedEmail = email.trim();

    if (!EMAIL_PATTERN.test(trimmedEmail)) {
      validationErrors.push("Please enter a valid email address.");
    }
    if (password.length < MIN_PASSWORD_LENGTH) {
      validationErrors.push(`Password must be at least ${MIN_PASSWORD_LENGTH} characters.`);
    }
    if (password !== passwordConfirmation) {
      validationErrors.push("Password confirmation must match password.");
    }

    if (validationErrors.length > 0) {
      setErrors(validationErrors);
      return;
    }

    setErrors([]);
    setSubmitting(true);
    try {
      await register({
        email: trimmedEmail,
        password,
        password_confirmation: passwordConfirmation
      });
      navigate("/login", {
        replace: true,
        state: {
          from: locationState?.from,
          successMessage: "Account created successfully. Please sign in to continue."
        }
      });
    } catch (err: unknown) {
      setErrors(
        err instanceof ApiError ? err.messages : ["Unable to register. Please try again."]
      );
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <section className="motion-rise mx-auto max-w-md rounded-card border border-divider bg-surface p-6">
      <h1 className="font-display text-section-heading text-ink">Create account</h1>
      <p className="mt-1 text-meta text-muted">Create an account to book tickets.</p>

      {errors.length > 0 && (
        <div
          id="register-errors"
          role="alert"
          className="motion-fade mt-4 rounded-control border border-danger/25 bg-danger/5 px-4 py-3 text-meta text-danger"
        >
          <ul className="list-disc space-y-1 pl-4">
            {errors.map((message) => (
              <li key={message}>{message}</li>
            ))}
          </ul>
        </div>
      )}

      <form onSubmit={handleSubmit} className="mt-5 space-y-4" noValidate>
        <div>
          <label htmlFor="register-email" className="block text-label text-ink">
            Email
          </label>
          <input
            id="register-email"
            name="email"
            type="email"
            autoComplete="email"
            required
            aria-describedby={errors.length > 0 ? "register-errors" : undefined}
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
          />
        </div>

        <div>
          <label htmlFor="register-password" className="block text-label text-ink">
            Password
          </label>
          <input
            id="register-password"
            name="password"
            type="password"
            autoComplete="new-password"
            required
            aria-describedby={
              errors.length > 0 ? "register-password-hint register-errors" : "register-password-hint"
            }
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
          />
          <p id="register-password-hint" className="mt-1 text-meta text-muted">
            At least 8 characters
          </p>
        </div>

        <div>
          <label htmlFor="register-password-confirmation" className="block text-label text-ink">
            Confirm password
          </label>
          <input
            id="register-password-confirmation"
            name="password_confirmation"
            type="password"
            autoComplete="new-password"
            required
            aria-describedby={errors.length > 0 ? "register-errors" : undefined}
            value={passwordConfirmation}
            onChange={(e) => setPasswordConfirmation(e.target.value)}
            className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
          />
        </div>

        <button
          type="submit"
          disabled={submitting}
          className="inline-flex min-h-[44px] w-full items-center justify-center rounded-control bg-primary px-4 py-2 text-label text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60"
        >
          {submitting && <span aria-hidden="true" className="motion-spinner" />}
          {submitting ? "Creating account..." : "Create account"}
        </button>
      </form>

      <p className="mt-4 text-center text-meta text-muted">
        Already have an account?{" "}
        <Link
          to="/login"
          state={{ from: locationState?.from }}
          className="font-medium text-primary hover:text-primary-hover"
        >
          Sign in
        </Link>
      </p>
    </section>
  );
}
