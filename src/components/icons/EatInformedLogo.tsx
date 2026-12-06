import type { SVGProps } from 'react';

export function EatInformedLogo({ width = 40, height = 40, ...props }: SVGProps<SVGSVGElement>) {
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      viewBox="0 0 128 128"
      width={width}
      height={height}
      aria-hidden="true"
      focusable="false"
      {...props}
    >
      <path
        d="M47 22H55C64 22 70 27 72 35C82 22 96 17 111 19C112 35 101 47 85 47H48V53H83Q94 53 94 64T83 75H48V84H96Q108 84 108 96T96 108H46Q20 108 20 82V48Q20 22 47 22Z"
        fill="currentColor"
      />
    </svg>
  );
}
