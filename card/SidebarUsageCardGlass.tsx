import { useId, useLayoutEffect, useRef, useState, type PointerEvent, type ReactNode } from "react";

import { cn } from "../../lib/utils";
import "./SidebarUsageCardGlass.css";

/** How far the rim bends what lies behind it, in pixels, and how wide that rim is. */
const REFRACTION_PX = 44;
const BEZEL_PX = 14;
const RADIUS_PX = 16;

interface Size {
  readonly width: number;
  readonly height: number;
}

/**
 * Displacement map for the lens: red encodes the horizontal shift and blue the vertical one.
 * The neutral grey plate in the middle leaves the centre flat, so only the rim refracts.
 */
function lensMap({ width, height }: Size): string {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}"><defs><linearGradient id="x" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#f00"/></linearGradient><linearGradient id="y" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#00f"/></linearGradient><filter id="b" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="${BEZEL_PX / 2}"/></filter></defs><rect width="100%" height="100%" fill="#000"/><rect width="100%" height="100%" fill="url(#x)"/><rect width="100%" height="100%" fill="url(#y)" style="mix-blend-mode:screen"/><rect x="${BEZEL_PX}" y="${BEZEL_PX}" width="${Math.max(0, width - 2 * BEZEL_PX)}" height="${Math.max(0, height - 2 * BEZEL_PX)}" rx="${RADIUS_PX}" fill="#800080" filter="url(#b)"/></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}

/** Black and white brands would only fog the glass, so they glow in a cool blue instead. */
const NEUTRAL_GLOW = "#4f7dff";

/** Pools of each provider's colour: the sidebar is flat, and glass needs something to bend. */
function glowImage(tints: readonly string[]): string {
  const spots = ["6% 4%", "100% 52%", "10% 100%", "88% 0%"];
  return spots
    .map((spot, index) => {
      const brand = tints[index % Math.max(1, tints.length)] ?? NEUTRAL_GLOW;
      const tint = brand.includes("foreground") ? NEUTRAL_GLOW : brand;
      return `radial-gradient(circle at ${spot}, color-mix(in srgb, ${tint} var(--usage-glass-tint), transparent) 0 14%, transparent 44%)`;
    })
    .join(", ");
}

/** Liquid-glass surface: a refracting, frosted pane with a lit rim that follows the pointer. */
export function UsageGlass({
  tints,
  className,
  children,
}: {
  readonly tints: readonly string[];
  readonly className?: string;
  readonly children: ReactNode;
}) {
  const rootRef = useRef<HTMLDivElement>(null);
  const filterId = `usage-glass-${useId().replace(/[^a-zA-Z0-9_-]/g, "")}`;
  const [size, setSize] = useState<Size | null>(null);

  // The lens map has to match the card's exact size, which changes with the sidebar's width.
  useLayoutEffect(() => {
    const root = rootRef.current;
    if (root === null) return;
    const measure = () => {
      const width = Math.round(root.offsetWidth);
      const height = Math.round(root.offsetHeight);
      if (width === 0 || height === 0) return;
      setSize((previous) =>
        previous?.width === width && previous.height === height ? previous : { width, height },
      );
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(root);
    return () => observer.disconnect();
  }, []);

  const followPointer = (event: PointerEvent<HTMLDivElement>) => {
    const bounds = event.currentTarget.getBoundingClientRect();
    event.currentTarget.style.setProperty("--usage-glass-x", `${event.clientX - bounds.left}px`);
    event.currentTarget.style.setProperty("--usage-glass-y", `${event.clientY - bounds.top}px`);
  };

  // T3 Code sets --glass-backdrop-filter to none when its own glass setting is fully opaque.
  const frost = "blur(5px) saturate(1.7)";
  const backdrop = `var(--glass-backdrop-filter, ${size ? `url(#${filterId}) ` : ""}${frost})`;

  return (
    <div ref={rootRef} data-usage-glass="" className="usage-glass" onPointerMove={followPointer}>
      {size ? (
        <svg aria-hidden className="usage-glass-defs" width="0" height="0">
          <filter
            id={filterId}
            x="0"
            y="0"
            width={size.width}
            height={size.height}
            filterUnits="userSpaceOnUse"
            primitiveUnits="userSpaceOnUse"
            colorInterpolationFilters="sRGB"
          >
            <feImage
              href={lensMap(size)}
              x="0"
              y="0"
              width={size.width}
              height={size.height}
              preserveAspectRatio="none"
              result="lens"
            />
            <feDisplacementMap
              in="SourceGraphic"
              in2="lens"
              scale={-REFRACTION_PX}
              xChannelSelector="R"
              yChannelSelector="B"
            />
          </filter>
        </svg>
      ) : null}
      <div aria-hidden className="usage-glass-glow" style={{ backgroundImage: glowImage(tints) }} />
      <div aria-hidden className="usage-glass-pane" style={{ backdropFilter: backdrop }} />
      <div aria-hidden className="usage-glass-shine" />
      <div aria-hidden className="usage-glass-rim" />
      <div className={cn("relative", className)}>{children}</div>
    </div>
  );
}
