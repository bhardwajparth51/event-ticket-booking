import { BrowserRouter, Link, NavLink, Route, Routes } from "react-router-dom";
import { AuthProvider } from "./auth/AuthProvider";
import { useAuth } from "./auth/session";
import { ProtectedRoute } from "./components/ProtectedRoute";
import { AdminEventsPage } from "./pages/AdminEventsPage";
import { EventsPage } from "./pages/EventsPage";
import { LoginPage } from "./pages/LoginPage";
import { MyBookingsPage } from "./pages/MyBookingsPage";
import { RegisterPage } from "./pages/RegisterPage";

function navLinkClassName({ isActive }: { isActive: boolean }): string {
  return `inline-flex min-h-[44px] items-center rounded-control px-2.5 ${
    isActive
      ? "font-semibold text-primary underline decoration-2 underline-offset-4"
      : "text-ink hover:text-primary"
  }`;
}

function NotFoundPage() {
  return (
    <section className="mx-auto max-w-lg rounded-card border border-divider bg-surface p-6 text-center">
      <h1 className="font-display text-page-title text-ink">Page not found</h1>
      <p className="mt-2 text-body text-muted">
        The page you requested does not exist or may have moved.
      </p>
      <Link
        to="/"
        className="mt-5 inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover"
      >
        Browse upcoming events
      </Link>
    </section>
  );
}

function AppHeader() {
  const { user, logout } = useAuth();

  return (
    <header className="border-b border-divider bg-surface">
      <div className="mx-auto flex max-w-5xl flex-wrap items-center justify-between gap-2 px-4 py-2 sm:gap-4">
        <Link
          to="/"
          className="inline-flex min-h-[44px] items-center font-display text-event-name text-ink hover:text-primary"
        >
          Event Ticket Booking
        </Link>

        <nav aria-label="Primary navigation" className="flex flex-wrap items-center gap-2 text-label sm:gap-3">
          <NavLink to="/" end className={navLinkClassName}>
            Events
          </NavLink>

          {user ? (
            <>
              <NavLink to="/bookings" className={navLinkClassName}>
                My bookings
              </NavLink>
              {user.role === "admin" && (
                <NavLink to="/admin/events" className={navLinkClassName}>
                  Admin events
                </NavLink>
              )}
              <span className="max-w-full break-all text-meta text-muted">
                {user.email} ({user.role})
              </span>
              <button
                type="button"
                onClick={logout}
                className="inline-flex min-h-[44px] items-center rounded-control px-2.5 text-label text-ink hover:bg-canvas hover:text-primary"
              >
                Log out
              </button>
            </>
          ) : (
            <>
              <NavLink to="/login" className={navLinkClassName}>
                Sign in
              </NavLink>
              <NavLink to="/register" className={navLinkClassName}>
                Create account
              </NavLink>
            </>
          )}
        </nav>
      </div>
    </header>
  );
}

export function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <div className="min-h-screen bg-canvas text-ink">
          <a
            href="#main-content"
            className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:rounded-control focus:bg-surface focus:px-4 focus:py-2 focus:text-label focus:text-ink focus:shadow-md"
          >
            Skip to main content
          </a>
          <AppHeader />
          <main id="main-content" tabIndex={-1} className="mx-auto max-w-5xl px-4 py-4 sm:py-5 focus:outline-none">
            <Routes>
              <Route path="/" element={<EventsPage />} />
              <Route path="/login" element={<LoginPage />} />
              <Route path="/register" element={<RegisterPage />} />
              <Route
                path="/bookings"
                element={
                  <ProtectedRoute>
                    <MyBookingsPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="/admin/events"
                element={
                  <ProtectedRoute requiredRole="admin">
                    <AdminEventsPage />
                  </ProtectedRoute>
                }
              />
              <Route path="*" element={<NotFoundPage />} />
            </Routes>
          </main>
        </div>
      </BrowserRouter>
    </AuthProvider>
  );
}

export default App;
