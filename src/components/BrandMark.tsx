interface BrandMarkProps {
  size?: number;
  className?: string;
}

export function BrandMark({ size = 36, className = "" }: BrandMarkProps) {
  return (
    <svg
      className={className}
      width={size}
      height={size}
      viewBox="0 0 40 40"
      fill="none"
      aria-hidden="true"
    >
      <rect width="40" height="40" rx="12" fill="#191815" />
      <circle cx="20" cy="20" r="9.2" stroke="#F8F4EB" strokeWidth="1.35" opacity="0.94" />
      <circle cx="24.4" cy="14.9" r="5.1" fill="#E8562D" />
      <circle cx="20" cy="20" r="2.25" fill="#F8F4EB" />
    </svg>
  );
}
