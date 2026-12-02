import type { Metadata } from "next";
import "./globals.css";
export const metadata: Metadata = { title: "CKA Practice Lab", description: "개인용 Kubernetes 실습 및 자동 채점" };
export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="ko"><body>{children}</body></html>;
}
