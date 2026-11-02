import jpeg from "jpeg-js";
import { fail } from "./http-error";

// Decode and re-encode; EXIF, GPS, comments and untrusted JPEG metadata are not retained.
export function normalizeDocumentImage(bytes: Uint8Array) {
  if (
    bytes.byteLength > 1024 * 1024 ||
    bytes[0] !== 0xff ||
    bytes[1] !== 0xd8
  ) {
    fail(400, "Choose a JPEG photo up to 1 MB");
  }
  try {
    const decoded = jpeg.decode(bytes, {
      useTArray: true,
      maxResolutionInMP: 2,
      maxMemoryUsageInMB: 32,
      tolerantDecoding: false,
    });
    if (
      decoded.width > 1600 ||
      decoded.height > 1600 ||
      decoded.width < 1 ||
      decoded.height < 1
    ) {
      fail(400, "Choose a photo up to 1600 pixels on each side");
    }
    for (const quality of [75, 55, 35]) {
      const encoded = jpeg.encode(
        { width: decoded.width, height: decoded.height, data: decoded.data },
        quality,
      );
      if (encoded.data.byteLength <= 150000) {
        return {
          bytes: new Uint8Array(encoded.data),
          width: decoded.width,
          height: decoded.height,
        };
      }
    }
  } catch {
    fail(
      400,
      "This photo could not be read safely. Choose a smaller JPEG photo",
    );
  }
  return fail(400, "Choose a smaller photo before uploading");
}
