import React, { useEffect, useState } from "react";
import QRCode from "qrcode";

export interface ShareQrCodeProps {
  value: string;
}

export const ShareQrCode: React.FC<ShareQrCodeProps> = ({ value }) => {
  const [svgMarkup, setSvgMarkup] = useState<string>("");

  useEffect(() => {
    let cancelled = false;
    if (!value) {
      setSvgMarkup("");
      return;
    }
    void QRCode.toString(value, {
      type: "svg",
      margin: 1,
      width: 156,
      color: {
        dark: "#111111",
        light: "#ffffff",
      },
      errorCorrectionLevel: "M",
    })
      .then((svg) => {
        if (!cancelled) setSvgMarkup(svg);
      })
      .catch(() => {
        if (!cancelled) setSvgMarkup("");
      });
    return () => {
      cancelled = true;
    };
  }, [value]);

  if (!svgMarkup) return null;

  return (
    <div className="flex flex-col items-center gap-2">
      <div
        role="img"
        aria-label="集數分享 QR Code"
        className="overflow-hidden rounded-2xl border border-separator-border bg-white p-2.5 shadow-card"
        dangerouslySetInnerHTML={{ __html: svgMarkup }}
      />
      <p className="text-center text-caption-1-regular text-text-secondary">
        使用手機或平板掃描 QR Code 即刻線上開播
      </p>
    </div>
  );
};

export default ShareQrCode;
