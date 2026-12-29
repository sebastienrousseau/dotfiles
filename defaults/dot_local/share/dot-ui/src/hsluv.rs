// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How far apart two colours look: their distance in `HSLuv`, computed as
//! go-colorful's `DistanceHSLuv` does, so that a colour comes down to the same
//! one of a small palette as it did in the Go program this replaces.

/// The white `HSLuv` measures against.
const WHITE: [f64; 3] = [0.950_455_927_051_67, 1.0, 1.089_057_750_759_878];

/// From CIE XYZ to linear sRGB.
const TO_RGB: [[f64; 3]; 3] = [
    [
        3.240_969_941_904_521_4,
        -1.537_383_177_570_093_5,
        -0.498_610_760_293_003_3,
    ],
    [
        -0.969_243_636_280_879_8,
        1.875_967_501_507_720_7,
        0.041_555_057_407_175_61,
    ],
    [
        0.055_630_079_696_993_61,
        -0.203_976_958_888_976_57,
        1.056_971_514_242_878_6,
    ],
];

/// The distance between two sRGB colours, channels from 0 to 1.
pub(crate) fn distance(a: [f64; 3], b: [f64; 3]) -> f64 {
    let (a, b) = (hsluv(a), hsluv(b));
    let [hue, saturation, lightness] = [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
    ((hue / 100.0) * (hue / 100.0) + saturation * saturation + lightness * lightness).sqrt()
}

/// A channel without sRGB's gamma.
pub(crate) fn linear(v: f64) -> f64 {
    if v <= 0.04045 {
        v / 12.92
    } else {
        ((v + 0.055) / 1.055).powf(2.4)
    }
}

/// Hue (0 to 360), saturation and lightness (0 to 1).
fn hsluv(colour: [f64; 3]) -> [f64; 3] {
    let [lightness, u, v] = luv(xyz(colour.map(linear)));
    // go-colorful takes a blue at 270 degrees and a teal at 225 for red.
    let hue = if (v - u).abs() > 1e-4 && u.abs() > 1e-4 {
        (57.295_779_513_082_32 * v.atan2(u) + 360.0) % 360.0
    } else {
        0.0
    };
    let (chroma, lightness) = ((u * u + v * v).sqrt() * 100.0, lightness * 100.0);
    let saturation = if (0.000_000_01..=99.999_999_9).contains(&lightness) {
        chroma / greatest_chroma(lightness, hue)
    } else {
        0.0
    };
    [
        hue,
        saturation.clamp(0.0, 1.0),
        (lightness / 100.0).clamp(0.0, 1.0),
    ]
}

/// CIE XYZ of a linear colour.
fn xyz([r, g, b]: [f64; 3]) -> [f64; 3] {
    [
        0.412_390_799_265_959_5 * r + 0.357_584_339_383_877_96 * g + 0.180_480_788_401_834_3 * b,
        0.212_639_005_871_510_36 * r + 0.715_168_678_767_755_9 * g + 0.072_192_315_360_733_71 * b,
        0.019_330_818_715_591_85 * r + 0.119_194_779_794_625_99 * g + 0.950_532_152_249_660_6 * b,
    ]
}

/// CIE L*u*v*, its lightness from 0 to 1.
fn luv(colour: [f64; 3]) -> [f64; 3] {
    let y = colour[1];
    let lightness = if y <= 6.0 / 29.0 * 6.0 / 29.0 * 6.0 / 29.0 {
        y * (29.0 / 3.0 * 29.0 / 3.0 * 29.0 / 3.0) / 100.0
    } else {
        1.16 * y.cbrt() - 0.16
    };
    let ([u, v], [white_u, white_v]) = (chromaticity(colour), chromaticity(WHITE));
    [
        lightness,
        13.0 * lightness * (u - white_u),
        13.0 * lightness * (v - white_v),
    ]
}

/// The u' and v' of CIE XYZ.
fn chromaticity([x, y, z]: [f64; 3]) -> [f64; 2] {
    let sum = x + 15.0 * y + 3.0 * z;
    if sum == 0.0 {
        [0.0, 0.0]
    } else {
        [4.0 * x / sum, 9.0 * y / sum]
    }
}

/// The most colourful sRGB can be at this lightness (0 to 100) and hue.
fn greatest_chroma(lightness: f64, hue: f64) -> f64 {
    let angle = hue / 360.0 * std::f64::consts::PI * 2.0;
    edges(lightness)
        .iter()
        .map(|[slope, offset]| offset / (angle.sin() - slope * angle.cos()))
        .filter(|length| length.is_sign_positive())
        .fold(f64::MAX, f64::min)
}

/// The six lines around the colours sRGB has at this lightness.
fn edges(lightness: f64) -> [[f64; 2]; 6] {
    // The definition has another scale below a lightness of 8. It moves only
    // the lines where a channel is full, and no colour so dark is near one.
    let scale = (lightness + 16.0).powi(3) / 1_560_896.0;
    let line = |m: [f64; 3], full: f64| {
        let slope = (284_517.0 * m[0] - 94_839.0 * m[2]) * scale;
        let offset = (838_422.0 * m[2] + 769_860.0 * m[1] + 731_718.0 * m[0]) * lightness * scale
            - 769_860.0 * full * lightness;
        let below = (632_260.0 * m[2] - 126_452.0 * m[1]) * scale + 126_452.0 * full;
        [slope / below, offset / below]
    };
    let [red, green, blue] = TO_RGB;
    [
        line(red, 0.0),
        line(red, 1.0),
        line(green, 0.0),
        line(green, 1.0),
        line(blue, 0.0),
        line(blue, 1.0),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn red_is_nearer_to_orange_than_to_blue() {
        let (red, orange, blue) = ([1.0, 0.0, 0.0], [1.0, 0.5, 0.0], [0.0, 0.0, 1.0]);
        assert!(distance(red, orange) < distance(red, blue));
        assert!(distance(red, red) < 1e-12);
    }

    #[test]
    fn black_and_white_have_no_saturation() {
        let [_, saturation, lightness] = hsluv([1.0; 3]);
        assert!(saturation < 1e-9 && lightness > 0.999_999);
        assert!(hsluv([0.0; 3]).iter().all(|v| *v < 1e-9));
    }
    /// Colours, and what the published definition of `HSLuv` makes of them:
    /// computed apart from this code, with the edge of sRGB found by trying.
    const KNOWN: [([f64; 3], [f64; 3]); 10] = [
        ([1.0, 0.0, 0.0], [12.17705, 1.0, 0.53237]),
        ([0.0, 1.0, 0.0], [127.71501, 1.0, 0.87736]),
        ([0.0, 0.0, 1.0], [265.87432, 1.0, 0.32301]),
        ([0.2, 0.4, 0.6], [246.94244, 0.78451, 0.42009]),
        ([0.8, 0.7, 0.3], [70.67775, 0.81572, 0.73159]),
        ([0.6, 0.2, 0.5], [324.87411, 0.7377, 0.39047]),
        ([0.04, 0.02, 0.03], [333.47361, 0.22929, 0.01746]),
        ([0.1, 0.3, 0.1], [127.71501, 0.78972, 0.28176]),
        ([0.9, 0.8, 0.95], [293.57813, 0.69016, 0.85176]),
        ([0.02, 0.03, 0.05], [248.67804, 0.38576, 0.02054]),
    ];

    #[test]
    fn colours_have_the_numbers_of_the_published_definition() {
        for (colour, want) in KNOWN {
            for (got, want) in hsluv(colour).into_iter().zip(want) {
                assert!((got - want).abs() < 2e-4, "{colour:?}: {got} for {want}");
            }
        }
    }

    #[test]
    fn a_hue_that_go_took_for_red_is_red_here_too() {
        for colour in [[28.0, 0.0, 96.0], [1.0, 145.0, 180.0]] {
            let [hue, saturation, _] = hsluv(colour.map(|channel| channel / 255.0));
            assert!(hue < 1e-9 && saturation > 0.1, "{colour:?}: {hue}");
        }
    }

    #[test]
    fn a_distance_counts_hue_saturation_and_lightness() {
        let near = |got: f64, want: f64| assert!((got - want).abs() < 1e-4, "{got} for {want}");
        near(distance(KNOWN[0].0, KNOWN[1].0), 1.20579);
        near(distance(KNOWN[3].0, KNOWN[4].0), 1.79023);
        near(distance(KNOWN[4].0, KNOWN[3].0), 1.79023);
    }
}
