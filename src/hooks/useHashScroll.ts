import { useEffect } from "react";
import { useLocation } from "react-router-dom";

/** Scroll to an anchor after SPA navigation, allowing the page to mount first. */
export function useHashScroll() {
  const { hash, key } = useLocation();

  useEffect(() => {
    const id = hash.replace("#", "");
    if (!id) return;
    const timer = window.setTimeout(() => {
      const element = document.getElementById(id);
      if (!element) return;
      const top = element.getBoundingClientRect().top + window.scrollY - 80;
      window.scrollTo({ top, behavior: "smooth" });
    }, 50);
    return () => window.clearTimeout(timer);
  }, [hash, key]);
}