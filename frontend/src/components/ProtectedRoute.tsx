import type { ReactNode } from "react";
import { Link, Navigate, useLocation } from "react-router-dom";
import { useAuth } from "../auth/session";
import type { UserRole } from "../types/api";

interface ProtectedRouteProps {
  requiredRole?: UserRole;
  children: ReactNode;
}

export function ProtectedRoute({ requiredRole, children }: ProtectedRouteProps) {
  const { user } = useAuth();
  const location = useLocation();

  if (!user) {
    return <Navigate to="/login" replace state={{ from: location.pathname }} />;
  }

  if (requiredRole && user.role !== requiredRole) {
    return (
      <section className="mx-auto max-w-lg rounded-card border border-danger/25 bg-surface p-6">
        <div role="alert" className="text-body text-danger">
          <h1 className="font-display text-section-heading text-ink">Access denied</h1>
          <p className="mt-2">You do not have permission to access this page.</p>
        </div>
        <Link
          to="/"
          className="mt-4 inline-flex min-h-[44px] items-center text-label text-primary hover:text-primary-hover"
        >
          Back to upcoming events
        </Link>
      </section>
    );
  }

  return <>{children}</>;
}
