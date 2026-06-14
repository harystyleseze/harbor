/**
 * A brass barometer: needle = live deviation of the Sepolia feed price from the
 * Lasna detector's rolling anchor, sweeping toward the PARK threshold.
 */
export function Barometer({
  devBps,
  parkBps,
  activateBps,
  feed,
  anchor,
}: {
  devBps: number;
  parkBps: number;
  activateBps: number;
  feed: string;
  anchor: string;
}) {
  const max = parkBps * 1.5;
  const clamp = Math.min(devBps, max);
  // sweep from -120° (0 deviation) to +120° (max)
  const angle = -120 + (clamp / max) * 240;
  const parkAngle = -120 + (parkBps / max) * 240;
  const calmAngle = -120 + (activateBps / max) * 240;

  const tick = (deg: number, len: number, color: string, w = 2) => {
    const r1 = 84;
    const r0 = r1 - len;
    const rad = ((deg - 90) * Math.PI) / 180;
    return (
      <line
        key={`${deg}-${len}`}
        x1={100 + r0 * Math.cos(rad)}
        y1={100 + r0 * Math.sin(rad)}
        x2={100 + r1 * Math.cos(rad)}
        y2={100 + r1 * Math.sin(rad)}
        stroke={color}
        strokeWidth={w}
      />
    );
  };

  return (
    <div className="flex flex-col items-center">
      <svg width="220" height="170" viewBox="0 0 200 150">
        {/* dial face */}
        <circle cx="100" cy="100" r="92" fill="rgba(10,21,38,0.9)" stroke="rgba(217,175,95,0.4)" />
        <circle cx="100" cy="100" r="86" fill="none" stroke="rgba(233,241,247,0.08)" />
        {/* graduation ticks */}
        {Array.from({ length: 25 }, (_, i) => -120 + i * 10).map((d) =>
          tick(d, d % 30 === 0 ? 12 : 6, "rgba(143,166,188,0.5)", d % 30 === 0 ? 2 : 1),
        )}
        {/* threshold marks */}
        {tick(calmAngle, 16, "#3ddc97", 3)}
        {tick(parkAngle, 16, "#ff5d5d", 3)}
        {/* needle */}
        <g transform={`rotate(${angle} 100 100)`} style={{ transition: "transform 1.2s cubic-bezier(.3,1.4,.4,1)" }}>
          <line x1="100" y1="100" x2="100" y2="26" stroke="#d9af5f" strokeWidth="2.5" />
          <circle cx="100" cy="100" r="6" fill="#d9af5f" />
        </g>
        <text x="100" y="132" textAnchor="middle" fill="#e9f1f7" fontSize="15" fontFamily="IBM Plex Mono" fontWeight="600">
          {(devBps / 100).toFixed(2)}%
        </text>
        <text x="100" y="146" textAnchor="middle" fill="#8fa6bc" fontSize="8" fontFamily="IBM Plex Mono" letterSpacing="2">
          DEVIATION FROM ANCHOR
        </text>
      </svg>
      <div className="mt-1 flex gap-6 text-[11px]">
        <span className="text-mist">
          feed <span className="readout text-foam">{feed}</span>
        </span>
        <span className="text-mist">
          anchor <span className="readout text-foam">{anchor}</span>
        </span>
        <span className="text-storm">park ≥ {(parkBps / 100).toFixed(1)}%</span>
      </div>
    </div>
  );
}
