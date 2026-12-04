/**
 * Chapter 1 v1.0 Multi-World Showcase — Declarative React/JSX Film Definition
 *
 * Clean 3-scene, 180-frame (6.00s @ 30fps, 1920x1080) multi-world `<Film>`
 * exercising EVERY `vello-motion` v1.0 primitive + `svg-os` connectors +
 * `fframes`-style timeline overlap transitions + Whisper `wordFrame()` cues:
 *
 *   - Scene 1 (60f, [0..60),   Vox Editorial Paper):
 *       `<RichText>` inline headline ("A hash signs a spelling, never a meaning.")
 *       with animated Vox yellow highlighter, emerald underline, crimson strike,
 *       port-attached `<Connector>`, and spring-scaled `<StampSlam>`.
 *
 *   - Scene 2 (60f, [50..110), 10f Crossfade, 3B1B Dark Vector Stage):
 *       Live 16x16 `<BitMatrix>` SHA-256 avalanche comparing real exact digests of
 *       `{"a":1,"b":2}` (`43258cff...`) vs `{"b":2,"a":1}` (`3fb75453...`) with
 *       131 / 256 (51.2%) glowing coral/mint flipped bits + live counter readout.
 *
 *   - Scene 3 (80f, [100..180), 10f Crossfade, Blueprint Engineering Stage):
 *       Auto-routed 4-node Sugiyama `<Diagram>` with curved Bezier connectors and
 *       traveling data orbs beside a publication-grade 2D `<LogPlot>` (`10^4 -> 10^13`
 *       rows JSON vs Packed scale flip with crossover beacon & callout pills).
 *
 * Compile standalone:
 *   node bridge/tsx_to_ir.mjs \
 *     --in examples/ch1_v1_multiscene.jsx \
 *     --out /var/tmp/vello-motion-target/ch1_v1_multiscene.json
 *
 * Compile bound to Whisper `timeline.json`:
 *   node bridge/tsx_to_ir.mjs \
 *     --in examples/ch1_v1_multiscene.jsx \
 *     --timeline path/to/timeline.json \
 *     --out /var/tmp/vello-motion-target/ch1_v1_multiscene.json
 */

import {
  Backdrop,
  BitMatrix,
  Connector,
  ConnectorRouting,
  Diagram,
  Easing,
  Film,
  FlexBox,
  LayoutDirection,
  LogPlot,
  PortSide,
  ProgressBar,
  RichText,
  SceneSlide,
  Span,
  StampSlam,
  Text,
  Transition,
  h,
  interpolate,
  keyframes,
  spring,
  wordFrame,
  wordFrameAfter,
} from "../bridge/dsl.mjs";

// Real exact SHA-256 digests (Hamming distance = 131 / 256 bits = 51.2%)
const SHA256_AB =
  "43258cff783fe7036d8a43033f830adfc60ec037382473548ac742b888292777";
const SHA256_BA =
  "3fb75453225c732a76b7899ea2096dda1455189c89817239732182f73fe5a09f";

function PayloadCard({
  id,
  tag,
  accent,
  bg,
  border,
  payload,
  digestShort,
  startFrame,
}) {
  return (
    <FlexBox
      id={id}
      style={{
        width: 560,
        padding: [18, 24],
        gap: 10,
        alignItems: "start",
      }}
      fill={bg}
      stroke={border}
      strokeWidth={1.8}
      borderRadius={12}
      shadow={{ offsetX: 0, offsetY: 8, blur: 16, color: "#15182118" }}
      opacity={interpolate([startFrame, startFrame + 10], [0, 1], {
        easing: Easing.easeOutCubic,
      })}
      transform={{
        translateY: spring({
          from: 18,
          to: 0,
          startFrame,
          stiffness: 200,
          damping: 20,
        }),
      }}
    >
      <Text
        fontFamily="mono"
        fontWeight="bold"
        fontSize={12.5}
        letterSpacing={1.1}
        color={accent}
      >
        {tag}
      </Text>
      <Text
        fontFamily="mono"
        fontWeight="bold"
        fontSize={24}
        color="#151821"
      >
        {payload}
      </Text>
      <Text
        fontFamily="mono"
        fontWeight="medium"
        fontSize={14}
        color="#475569"
      >
        {digestShort}
      </Text>
    </FlexBox>
  );
}

function DigestRowCard({
  id,
  badge,
  accent,
  badgeBg,
  payload,
  digestLine1,
  digestLine2,
  startFrame,
}) {
  return (
    <FlexBox
      id={id}
      style={{
        width: "100%",
        padding: [18, 22],
        gap: 10,
        alignItems: "start",
      }}
      fill="#0F182B"
      stroke={accent}
      strokeWidth={1.5}
      borderRadius={14}
      shadow={{ offsetX: 0, offsetY: 10, blur: 20, color: "#00000066" }}
      opacity={interpolate([startFrame, startFrame + 10], [0, 1], {
        easing: Easing.easeOutCubic,
      })}
      transform={{
        translateX: spring({
          from: -24,
          to: 0,
          startFrame,
          stiffness: 185,
          damping: 20,
        }),
      }}
    >
      <FlexBox
        style={{
          width: "100%",
          flexDirection: "row",
          justifyContent: "space_between",
          alignItems: "center",
        }}
      >
        <FlexBox
          style={{ padding: [4, 10] }}
          fill={badgeBg}
          stroke={accent}
          strokeWidth={1}
          borderRadius={6}
        >
          <Text
            fontFamily="mono"
            fontWeight="bold"
            fontSize={12.5}
            letterSpacing={0.9}
            color={accent}
          >
            {badge}
          </Text>
        </FlexBox>
        <Text fontFamily="mono" fontWeight="bold" fontSize={20} color="#F8FAFC">
          {payload}
        </Text>
      </FlexBox>

      <FlexBox style={{ gap: 2, width: "100%" }}>
        <Text
          fontFamily="mono"
          fontWeight="medium"
          fontSize={13.5}
          letterSpacing={0.5}
          color="#94A3B8"
        >
          {digestLine1}
        </Text>
        <Text
          fontFamily="mono"
          fontWeight="medium"
          fontSize={13.5}
          letterSpacing={0.5}
          color="#64748B"
        >
          {digestLine2}
        </Text>
      </FlexBox>
    </FlexBox>
  );
}

export default function buildChapter1V1Multiscene(ctx = {}) {
  const getScene = ctx.getScene ?? (() => null);

  // Optional Whisper timeline cue binding (falls back cleanly when compiled standalone)
  const s1Timing = getScene("s1_editorial_hash");
  const s2Timing = getScene("s2_sha256_avalanche");
  const s3Timing = getScene("s3_blueprint_scale");

  // Scene 1 cues (60 frames total)
  const s1SpellingCue = wordFrame(s1Timing, ["spelling", "canonical"], 0.16, 60);
  const s1MeaningCue = wordFrameAfter(
    s1Timing,
    ["meaning", "never"],
    s1SpellingCue + 8,
    0.40,
    60
  );
  const s1StampCue = wordFrameAfter(
    s1Timing,
    ["canonical", "one", "stamp"],
    s1MeaningCue + 8,
    0.58,
    60
  );

  // Scene 2 cues (60 frames total, overlaps Scene 1 by 10f -> [50..110))
  const s2SwapCue = wordFrame(s2Timing, ["swap", "json", "two"], 0.18, 60);
  const s2CascadeCue = wordFrameAfter(
    s2Timing,
    ["flip", "avalanche", "fifty"],
    s2SwapCue + 6,
    0.28,
    60
  );

  // Scene 3 cues (80 frames total, overlaps Scene 2 by 10f -> [100..180))
  const s3PipeCue = wordFrame(s3Timing, ["pipeline", "protobuf", "numbered"], 0.12, 80);
  const s3PlotCue = wordFrameAfter(
    s3Timing,
    ["scale", "growth", "thousand"],
    s3PipeCue + 8,
    0.24,
    80
  );

  // Total compiled frames = 60 + (60 - 10) + (80 - 10) = 180 frames (6.00s @ 30fps)
  return (
    <Film
      width={1920}
      height={1080}
      fps={30}
      audioMap={{
        sampleRate: 48000,
        durationSec: 6.0,
        sfxGain: 0.55,
        sfx: [
          { timeSec: 0.12, kind: { type: "paper_swish" }, pan: -0.2, gain: 0.7 },
          {
            timeSec: s1StampCue / 30.0,
            kind: { type: "stamp_thud" },
            pan: 0.25,
            gain: 0.95,
          },
          {
            timeSec: (50 + s2CascadeCue) / 30.0,
            kind: { type: "bit_cascade", pitchMul: 1.05 },
            pan: 0.15,
            gain: 0.85,
          },
          {
            timeSec: (100 + s3PipeCue) / 30.0,
            kind: { type: "chime", freqHz: 740.0, durS: 0.5 },
            pan: -0.3,
            gain: 0.65,
          },
          {
            timeSec: (100 + s3PlotCue + 22) / 30.0,
            kind: { type: "sonar_ping", freqHz: 920.0 },
            pan: 0.3,
            gain: 0.75,
          },
        ],
      }}
    >
      {/* =================================================================== */}
      {/* SCENE 1 (60f): Vox Editorial Paper — RichText + StampSlam           */}
      {/* =================================================================== */}
      <SceneSlide
        id="s1_editorial_hash"
        durationFrames={60}
        overlapPrevFrames={0}
        transition={Transition.cut}
        bgColor="#F6F1E7"
      >
        <Backdrop type="solid" color="#F6F1E7" />
        <Backdrop
          type="dot_grid"
          spacing={26}
          radius={1.15}
          color="#C9BDA6"
          opacity={0.46}
        />
        <Backdrop
          type="linear_gradient"
          start={[0.0, 0.0]}
          end={[0.0, 1.0]}
          stops={[
            { offset: 0.0, color: "#FFFFFF33" },
            { offset: 1.0, color: "#DED2BC38" },
          ]}
        />

        <FlexBox
          id="s1-root"
          style={{
            width: 1920,
            height: 1080,
            padding: [52, 88, 44, 88],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          {/* Editorial Masthead */}
          <FlexBox
            style={{
              width: "100%",
              flexDirection: "row",
              justifyContent: "space_between",
              alignItems: "center",
            }}
          >
            <FlexBox
              style={{ flexDirection: "row", alignItems: "center", gap: 16 }}
            >
              <FlexBox
                style={{ padding: [6, 14] }}
                fill="#151821"
                borderRadius={6}
              >
                <Text
                  fontFamily="mono"
                  fontWeight="bold"
                  fontSize={14}
                  letterSpacing={1.1}
                  color="#FFE24A"
                >
                  CHAPTER 01  ·  CANONICAL IDENTITY
                </Text>
              </FlexBox>
              <Text
                fontFamily="mono"
                fontWeight="semibold"
                fontSize={14}
                letterSpacing={0.8}
                color="#6B6559"
              >
                WORLD 01  ·  VOX EDITORIAL PAPER
              </Text>
            </FlexBox>

            <FlexBox
              style={{ padding: [6, 14] }}
              fill="#EFE7D6"
              stroke="#C9BDA6"
              strokeWidth={1.2}
              borderRadius={999}
            >
              <Text
                fontFamily="mono"
                fontWeight="bold"
                fontSize={13}
                color="#474239"
              >
                SCENE 01 / 03  ·  0.0s – 2.0s
              </Text>
            </FlexBox>
          </FlexBox>

          {/* Hero Editorial Paper Card */}
          <FlexBox
            id="s1-hero-card"
            style={{
              width: 1744,
              padding: [56, 72, 52, 72],
              gap: 44,
              alignItems: "center",
              justifyContent: "center",
            }}
            fill="#FFFDF9"
            stroke="#1E222B"
            strokeWidth={2.0}
            borderRadius={18}
            shadow={{ offsetX: 0, offsetY: 18, blur: 32, color: "#1518211E" }}
            opacity={interpolate([0, 10], [0, 1], { easing: Easing.easeOutCubic })}
            transform={{
              translateY: spring({
                from: 24,
                to: 0,
                startFrame: 0,
                stiffness: 180,
                damping: 22,
              }),
            }}
          >
            <Text
              fontFamily="mono"
              fontWeight="bold"
              fontSize={14}
              letterSpacing={2.0}
              color="#64748B"
            >
              AXIOM 01  ·  CRYPTOGRAPHIC SERIALIZATION
            </Text>

            {/* Rich Inline Typography Headline */}
            <RichText
              id="s1-rich-headline"
              style={{ width: 1520 }}
              fontFamily="serif"
              fontWeight="regular"
              fontSize={68}
              lineHeight={1.28}
              color="#151821"
              align="center"
            >
              A hash signs a{" "}
              <Span
                fontWeight="bold"
                color="#151821"
                highlightColor="#FFE24A"
                highlightProgress={interpolate(
                  [s1SpellingCue, s1SpellingCue + 14],
                  [0, 1],
                  { easing: Easing.easeOutCubic }
                )}
                highlightSkewDeg={-7.5}
                underlineColor="#059669"
                underlineProgress={interpolate(
                  [s1SpellingCue + 4, s1SpellingCue + 16],
                  [0, 1],
                  { easing: Easing.easeOutCubic }
                )}
              >
                spelling
              </Span>
              , never a{" "}
              <Span
                fontWeight="bold"
                italic={true}
                color="#DC2626"
                strikeColor="#DC2626"
                strikeProgress={interpolate(
                  [s1MeaningCue, s1MeaningCue + 14],
                  [0, 1],
                  { easing: Easing.easeOutCubic }
                )}
              >
                meaning
              </Span>
              .
            </RichText>

            {/* Side-by-side Equivalent Meaning / Divergent Bytes Comparison */}
            <FlexBox
              style={{
                width: "100%",
                flexDirection: "row",
                justifyContent: "space_between",
                alignItems: "center",
                padding: [8, 48],
              }}
            >
              <PayloadCard
                id="s1-payload-a"
                tag="SPELLING A  ·  CANONICAL ORDER"
                accent="#059669"
                bg="#F0FDF4"
                border="#34D399"
                payload='{"a":1,"b":2}'
                digestShort="sha256: 43258cff783fe703...8292777"
                startFrame={10}
              />

              <FlexBox
                style={{
                  width: 240,
                  height: 112,
                  justifyContent: "center",
                  alignItems: "center",
                }}
              >
                <Connector
                  fromId="s1-payload-a"
                  fromPort={PortSide.right}
                  toId="s1-payload-b"
                  toPort={PortSide.left}
                  routing={ConnectorRouting.curvedBezier}
                  strokeColor="#DC2626"
                  strokeWidth={2.6}
                  dash={[7, 5]}
                  arrowEnd={true}
                  arrowSize={11}
                  trimEnd={interpolate([18, 34], [0, 1], {
                    easing: Easing.easeOutCubic,
                  })}
                  label="≠ DIGEST"
                />
              </FlexBox>

              <PayloadCard
                id="s1-payload-b"
                tag="SPELLING B  ·  SWAPPED KEYS"
                accent="#DC2626"
                bg="#FEF2F2"
                border="#FB7185"
                payload='{"b":2,"a":1}'
                digestShort="sha256: 3fb75453225c732a...fe5a09f"
                startFrame={16}
              />
            </FlexBox>

            {/* Animated Rubber Stamp Slam */}
            <FlexBox
              style={{
                width: "100%",
                flexDirection: "row",
                justifyContent: "space_between",
                alignItems: "center",
                padding: [4, 48, 0, 48],
              }}
            >
              <Text
                fontFamily="sans"
                fontWeight="medium"
                fontSize={19}
                color="#475569"
              >
                Canonical encoding makes logical equivalence imply byte-for-byte identity.
              </Text>
              <StampSlam
                id="s1-canonical-stamp"
                text="CANONICAL · 1-TO-1"
                startFrame={s1StampCue}
                color="#059669"
                bgColor="#ECFDF5EB"
                rotateDeg={-6.5}
                fontSize={27}
                borderWidth={4.5}
                letterSpacing={2.2}
                padX={26}
                padY={12}
              />
            </FlexBox>
          </FlexBox>

          {/* Scene 1 Timeline Hairline */}
          <ProgressBar
            style={{ width: 1744, height: 6 }}
            progress={interpolate([0, 59], [0, 1])}
            trackColor="#DFD5C2"
            fillColor="#151821"
            fillColorEnd="#059669"
            borderRadius={3}
          />
        </FlexBox>
      </SceneSlide>

      {/* =================================================================== */}
      {/* SCENE 2 (60f, 10f Crossfade): 3B1B Dark Stage — 16x16 BitMatrix     */}
      {/* =================================================================== */}
      <SceneSlide
        id="s2_sha256_avalanche"
        durationFrames={60}
        overlapPrevFrames={10}
        transition={Transition.crossfade}
        bgColor="#090E1A"
      >
        <Backdrop type="solid" color="#090E1A" />
        <Backdrop
          type="radial_gradient"
          center={[0.62, 0.54]}
          radius={0.62}
          stops={[
            { offset: 0.0, color: "#1C3B6E68" },
            { offset: 0.55, color: "#0E1C3635" },
            { offset: 1.0, color: "#090E1A00" },
          ]}
        />
        <Backdrop
          type="math_grid"
          spacing={72}
          subdivisions={2}
          gridColor="#1E2F4F"
          subGridColor="#142038"
          opacity={0.56}
          showAxes={false}
        />

        <FlexBox
          id="s2-root"
          style={{
            width: 1920,
            height: 1080,
            padding: [42, 72, 36, 72],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          {/* Scene 2 Header */}
          <FlexBox
            style={{
              width: "100%",
              flexDirection: "row",
              justifyContent: "space_between",
              alignItems: "center",
            }}
          >
            <FlexBox style={{ gap: 8, alignItems: "start" }}>
              <FlexBox
                style={{ flexDirection: "row", alignItems: "center", gap: 14 }}
              >
                <FlexBox
                  style={{ padding: [4, 12] }}
                  fill="#0A2B40"
                  stroke="#38BDF8"
                  strokeWidth={1.2}
                  borderRadius={6}
                >
                  <Text
                    fontFamily="mono"
                    fontWeight="bold"
                    fontSize={13}
                    letterSpacing={1.0}
                    color="#7DD3FC"
                  >
                    SHA-256 AVALANCHE  ·  256-BIT DIGEST MATRIX
                  </Text>
                </FlexBox>
                <Text
                  fontFamily="mono"
                  fontWeight="medium"
                  fontSize={13}
                  letterSpacing={0.7}
                  color="#64748B"
                >
                  WORLD 02  ·  3B1B DARK VECTOR STAGE
                </Text>
              </FlexBox>
              <Text
                fontFamily="serif"
                fontWeight="bold"
                fontSize={42}
                color="#F8FAFC"
              >
                Swap Two JSON Keys, Flip 131 of 256 Bits
              </Text>
            </FlexBox>

            <FlexBox
              style={{
                padding: [10, 20],
                gap: 2,
                alignItems: "center",
              }}
              fill="#0E1A30"
              stroke="#34D399"
              strokeWidth={1.5}
              borderRadius={12}
              shadow={{ offsetX: 0, offsetY: 8, blur: 18, color: "#10B9812E" }}
            >
              <Text
                fontFamily="mono"
                fontWeight="semibold"
                fontSize={11.5}
                letterSpacing={1.1}
                color="#94A3B8"
              >
                HAMMING DISTANCE
              </Text>
              <Text
                fontFamily="mono"
                fontWeight="bold"
                fontSize={30}
                color="#34D399"
                counter={{
                  value: interpolate(
                    [s2CascadeCue, Math.min(54, s2CascadeCue + 28)],
                    [0, 131],
                    { easing: Easing.easeInOutCubic }
                  ),
                  decimals: 0,
                  prefix: "",
                  suffix: " / 256",
                }}
              />
            </FlexBox>
          </FlexBox>

          {/* Split Body: Digests Left + 16x16 BitMatrix Right */}
          <FlexBox
            style={{
              width: 1776,
              height: 812,
              flexDirection: "row",
              gap: 40,
              alignItems: "center",
              justifyContent: "space_between",
            }}
          >
            {/* Left Column: Exact Inputs, Digests & Editorial Insight */}
            <FlexBox
              style={{
                width: 684,
                height: 790,
                justifyContent: "space_between",
                alignItems: "center",
                gap: 18,
              }}
            >
              <DigestRowCard
                id="s2-digest-a"
                badge="DIGEST A"
                accent="#38BDF8"
                badgeBg="#0A2B40"
                payload='{"a":1,"b":2}'
                digestLine1={SHA256_AB.slice(0, 32)}
                digestLine2={SHA256_AB.slice(32)}
                startFrame={4}
              />

              <FlexBox
                style={{
                  width: "100%",
                  height: 62,
                  justifyContent: "center",
                  alignItems: "center",
                }}
              >
                <Connector
                  fromId="s2-digest-a"
                  fromPort={PortSide.bottom}
                  toId="s2-digest-b"
                  toPort={PortSide.top}
                  routing={ConnectorRouting.straight}
                  strokeColor="#FBBF24"
                  strokeWidth={2.8}
                  arrowEnd={true}
                  arrowSize={12}
                  trimEnd={interpolate([s2SwapCue, s2SwapCue + 10], [0, 1], {
                    easing: Easing.easeOutCubic,
                  })}
                  orbT={interpolate([s2SwapCue, s2SwapCue + 16], [0, 1], {
                    easing: Easing.easeInOutCubic,
                  })}
                  orbRadius={6.5}
                  orbColor="#FEF08A"
                  label="REORDER KEYS"
                />
              </FlexBox>

              <DigestRowCard
                id="s2-digest-b"
                badge="DIGEST B"
                accent="#FB7185"
                badgeBg="#2D1622"
                payload='{"b":2,"a":1}'
                digestLine1={SHA256_BA.slice(0, 32)}
                digestLine2={SHA256_BA.slice(32)}
                startFrame={10}
              />

              <FlexBox
                style={{
                  width: "100%",
                  padding: [22, 24],
                  gap: 14,
                }}
                fill="#0D1628"
                stroke="#233657"
                strokeWidth={1.5}
                borderRadius={14}
              >
                <RichText
                  style={{ width: 632 }}
                  fontFamily="sans"
                  fontSize={21}
                  lineHeight={1.45}
                  color="#CBD5E1"
                  align="left"
                >
                  A two-character key swap flips{" "}
                  <Span
                    fontWeight="bold"
                    color="#34D399"
                    underlineColor="#34D399"
                    underlineProgress={interpolate(
                      [s2CascadeCue + 8, s2CascadeCue + 24],
                      [0, 1],
                      { easing: Easing.easeOutCubic }
                    )}
                  >
                    51.2% of the digest
                  </Span>
                  : mint tiles flip 0 → 1 and coral tiles flip 1 → 0 across the
                  entire 16 × 16 matrix.
                </RichText>

                <FlexBox
                  style={{
                    width: "100%",
                    flexDirection: "row",
                    gap: 18,
                    alignItems: "center",
                  }}
                >
                  <FlexBox
                    style={{ padding: [5, 12] }}
                    fill="#0A3327"
                    stroke="#34D399"
                    strokeWidth={1}
                    borderRadius={6}
                  >
                    <Text fontFamily="mono" fontWeight="bold" fontSize={12.5} color="#6EE7B7">
                      ● 0 → 1 FLIPPED (MINT)
                    </Text>
                  </FlexBox>
                  <FlexBox
                    style={{ padding: [5, 12] }}
                    fill="#2D1622"
                    stroke="#FB7185"
                    strokeWidth={1}
                    borderRadius={6}
                  >
                    <Text fontFamily="mono" fontWeight="bold" fontSize={12.5} color="#FDA4AF">
                      ● 1 → 0 FLIPPED (CORAL)
                    </Text>
                  </FlexBox>
                </FlexBox>
              </FlexBox>
            </FlexBox>

            {/* Right Hero Column: Live 16x16 BitMatrix */}
            <FlexBox
              id="s2-matrix-card"
              style={{
                width: 1052,
                height: 796,
                padding: [18, 24],
                justifyContent: "center",
                alignItems: "center",
              }}
              fill="#0B1324"
              stroke="#243B61"
              strokeWidth={1.8}
              borderRadius={18}
              shadow={{ offsetX: 0, offsetY: 16, blur: 28, color: "#00000080" }}
            >
              <BitMatrix
                id="s2-sha256-matrix"
                style={{ width: 996, height: 752 }}
                hexA={SHA256_AB}
                hexB={SHA256_BA}
                rows={16}
                cols={16}
                flipProgress={interpolate(
                  [s2CascadeCue, Math.min(54, s2CascadeCue + 30)],
                  [0, 1],
                  { easing: Easing.easeInOutCubic }
                )}
                cellGap={4.5}
                borderRadius={5}
                zeroColor="#111B2E"
                oneColor="#1D3557"
                flipToOneColor="#34D399"
                flipToZeroColor="#FB7185"
                textColor="#E2E8F0"
                readoutColor="#F8FAFC"
                labelA='SHA-256({"a":1,"b":2})'
                labelB='SHA-256({"b":2,"a":1})'
                showBits={true}
                showReadout={true}
                showHexHeaders={true}
                glow={true}
              />
            </FlexBox>
          </FlexBox>

          <ProgressBar
            style={{ width: 1776, height: 6 }}
            progress={interpolate([0, 59], [0, 1])}
            trackColor="#16233C"
            fillColor="#38BDF8"
            fillColorEnd="#34D399"
            borderRadius={3}
            glow={true}
          />
        </FlexBox>
      </SceneSlide>

      {/* =================================================================== */}
      {/* SCENE 3 (80f, 10f Crossfade): Blueprint Stage — Diagram + LogPlot   */}
      {/* =================================================================== */}
      <SceneSlide
        id="s3_blueprint_scale"
        durationFrames={80}
        overlapPrevFrames={10}
        transition={Transition.crossfade}
        bgColor="#071526"
      >
        <Backdrop type="solid" color="#071526" />
        <Backdrop
          type="linear_gradient"
          start={[0.0, 0.0]}
          end={[1.0, 1.0]}
          stops={[
            { offset: 0.0, color: "#0C274766" },
            { offset: 1.0, color: "#050E1A88" },
          ]}
        />
        <Backdrop
          type="blueprint_grid"
          minorSpacing={32}
          majorEvery={4}
          minorColor="#122B4A"
          majorColor="#1E4678"
          opacity={0.72}
        />

        <FlexBox
          id="s3-root"
          style={{
            width: 1920,
            height: 1080,
            padding: [40, 64, 34, 64],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          {/* Blueprint Engineering Header */}
          <FlexBox
            style={{
              width: "100%",
              flexDirection: "row",
              justifyContent: "space_between",
              alignItems: "center",
            }}
          >
            <FlexBox style={{ gap: 8, alignItems: "start" }}>
              <FlexBox
                style={{ flexDirection: "row", alignItems: "center", gap: 14 }}
              >
                <FlexBox
                  style={{ padding: [4, 12] }}
                  fill="#0B2A4A"
                  stroke="#38BDF8"
                  strokeWidth={1.3}
                  borderRadius={6}
                >
                  <Text
                    fontFamily="mono"
                    fontWeight="bold"
                    fontSize={13}
                    letterSpacing={1.1}
                    color="#7DD3FC"
                  >
                    BLUEPRINT  ·  CANONICAL BINARY SCALE FLIP
                  </Text>
                </FlexBox>
                <Text
                  fontFamily="mono"
                  fontWeight="medium"
                  fontSize={13}
                  letterSpacing={0.7}
                  color="#7DA2CE"
                >
                  WORLD 03  ·  SUGIYAMA DAG × 2D LOG-LOG PLOT
                </Text>
              </FlexBox>
              <Text
                fontFamily="display"
                fontWeight="bold"
                fontSize={40}
                color="#F0F7FF"
              >
                Canonical Pipeline & Warehouse Scale Crossover (10^4 -> 10^13 Rows)
              </Text>
            </FlexBox>

            <FlexBox
              style={{ padding: [8, 18] }}
              fill="#0A1E36"
              stroke="#38BDF8"
              strokeWidth={1.2}
              borderRadius={8}
            >
              <Text
                fontFamily="mono"
                fontWeight="bold"
                fontSize={13.5}
                color="#BAE6FD"
              >
                SCENE 03 / 03  ·  -62.2% WIRE FOOTPRINT
              </Text>
            </FlexBox>
          </FlexBox>

          {/* Two-Column Blueprint Workspace: Sugiyama Diagram (Left) + LogPlot (Right) */}
          <FlexBox
            style={{
              width: 1792,
              height: 816,
              flexDirection: "row",
              gap: 32,
              alignItems: "center",
              justifyContent: "space_between",
            }}
          >
            {/* Left Blueprint Card: Auto-Routed Sugiyama 4-Node Pipeline */}
            <FlexBox
              id="s3-diagram-panel"
              style={{
                width: 816,
                height: 816,
                padding: [22, 26],
                gap: 14,
                alignItems: "center",
              }}
              fill="#081A30E8"
              stroke="#245285"
              strokeWidth={1.6}
              borderRadius={16}
              shadow={{ offsetX: 0, offsetY: 16, blur: 28, color: "#00000077" }}
            >
              <FlexBox
                style={{
                  width: "100%",
                  flexDirection: "row",
                  justifyContent: "space_between",
                  alignItems: "center",
                }}
              >
                <Text
                  fontFamily="mono"
                  fontWeight="bold"
                  fontSize={14}
                  letterSpacing={1.0}
                  color="#7DD3FC"
                >
                  SUGIYAMA 4-NODE CANONICAL PIPELINE
                </Text>
                <Text
                  fontFamily="mono"
                  fontWeight="medium"
                  fontSize={12.5}
                  color="#6490C2"
                >
                  CURVED BEZIER + TRAVELING ORBS
                </Text>
              </FlexBox>

              <Diagram
                id="s3-canonical-dag"
                style={{ width: 764, height: 726 }}
                direction={LayoutDirection.topToBottom}
                width={764}
                height={726}
                layerGap={116}
                nodeGap={64}
                defaultRouting={ConnectorRouting.curvedBezier}
                nodes={[
                  {
                    id: "ingest",
                    width: 280,
                    height: 92,
                    rank: 0,
                    label: "01 · JSON INGEST",
                    sublabel: "45 B/row · unordered keys",
                    accent: "#FB7185",
                    fill: "#1E1426",
                    stroke: "#FB7185",
                  },
                  {
                    id: "canonical",
                    width: 270,
                    height: 92,
                    rank: 1,
                    label: "02 · CANONICAL SORT",
                    sublabel: "lexicographic key order",
                    accent: "#38BDF8",
                    fill: "#0B243D",
                    stroke: "#38BDF8",
                  },
                  {
                    id: "digest",
                    width: 270,
                    height: 92,
                    rank: 1,
                    label: "03 · SHA-256 SEAL",
                    sublabel: "256-bit content identity",
                    accent: "#FBBF24",
                    fill: "#261E0C",
                    stroke: "#FBBF24",
                  },
                  {
                    id: "packed",
                    width: 320,
                    height: 96,
                    rank: 2,
                    label: "04 · PACKED BINARY",
                    sublabel: "17 B/row · zero-copy varint",
                    accent: "#34D399",
                    fill: "#092920",
                    stroke: "#34D399",
                  },
                ]}
                edges={[
                  {
                    fromId: "ingest",
                    toId: "canonical",
                    routing: ConnectorRouting.curvedBezier,
                    strokeColor: "#38BDF8",
                    strokeWidth: 3.0,
                    arrowEnd: true,
                    arrowSize: 12,
                    trimEnd: interpolate([s3PipeCue, s3PipeCue + 16], [0, 1], {
                      easing: Easing.easeOutCubic,
                    }),
                    orbT: keyframes([
                      { frame: s3PipeCue + 8, value: 0.0, easing: Easing.easeInOutCubic },
                      { frame: s3PipeCue + 36, value: 1.0, easing: Easing.linear },
                      { frame: s3PipeCue + 37, value: 0.0, easing: Easing.easeInOutCubic },
                      { frame: 76, value: 1.0 },
                    ]),
                    orbRadius: 6.5,
                    orbColor: "#BAE6FD",
                    label: "normalize",
                  },
                  {
                    fromId: "ingest",
                    toId: "digest",
                    routing: ConnectorRouting.curvedBezier,
                    strokeColor: "#FBBF24",
                    strokeWidth: 3.0,
                    arrowEnd: true,
                    arrowSize: 12,
                    trimEnd: interpolate(
                      [s3PipeCue + 4, s3PipeCue + 20],
                      [0, 1],
                      { easing: Easing.easeOutCubic }
                    ),
                    orbT: keyframes([
                      { frame: s3PipeCue + 12, value: 0.0, easing: Easing.easeInOutCubic },
                      { frame: s3PipeCue + 42, value: 1.0, easing: Easing.linear },
                      { frame: s3PipeCue + 43, value: 0.0, easing: Easing.easeInOutCubic },
                      { frame: 78, value: 1.0 },
                    ]),
                    orbRadius: 6.5,
                    orbColor: "#FEF08A",
                    label: "hash",
                  },
                  {
                    fromId: "canonical",
                    toId: "packed",
                    routing: ConnectorRouting.curvedBezier,
                    strokeColor: "#34D399",
                    strokeWidth: 3.0,
                    arrowEnd: true,
                    arrowSize: 12,
                    trimEnd: interpolate(
                      [s3PipeCue + 14, s3PipeCue + 30],
                      [0, 1],
                      { easing: Easing.easeOutCubic }
                    ),
                    orbT: interpolate([s3PipeCue + 22, 74], [0, 1], {
                      easing: Easing.easeInOutCubic,
                    }),
                    orbRadius: 7.0,
                    orbColor: "#A7F3D0",
                    label: "varint pack",
                  },
                  {
                    fromId: "digest",
                    toId: "packed",
                    routing: ConnectorRouting.curvedBezier,
                    strokeColor: "#A78BFA",
                    strokeWidth: 3.0,
                    arrowEnd: true,
                    arrowSize: 12,
                    trimEnd: interpolate(
                      [s3PipeCue + 18, s3PipeCue + 34],
                      [0, 1],
                      { easing: Easing.easeOutCubic }
                    ),
                    orbT: interpolate([s3PipeCue + 26, 76], [0, 1], {
                      easing: Easing.easeInOutCubic,
                    }),
                    orbRadius: 7.0,
                    orbColor: "#DDD6FE",
                    label: "seal frame",
                  },
                ]}
              />
            </FlexBox>

            {/* Right Blueprint Card: Publication-Grade 2D Log-Log Plot */}
            <LogPlot
              id="s3-scale-log-plot"
              style={{ width: 944, height: 816 }}
              xMinExp={4}
              xMaxExp={13}
              yMinExp={5}
              yMaxExp={15}
              title="WAREHOUSE SCALE FLIP: JSON vs PACKED BINARY"
              xLabel="ROWS INGESTED (LOG10 SCALE)"
              yLabel="WIRE + PARSE FOOTPRINT (BYTES, LOG10)"
              revealProgress={interpolate(
                [s3PlotCue, Math.min(72, s3PlotCue + 42)],
                [0, 1],
                { easing: Easing.easeOutCubic }
              )}
              crossoverX={1e8}
              crossoverLabel="SCALE FLIP · 10^8 ROWS"
              bgColor="#081A30EB"
              gridColor="#1E4678"
              minorGridColor="#102744"
              axisColor="#7DA2CE"
              textColor="#E2E8F0"
              showMinorGrid={true}
              showLegend={true}
              borderRadius={16}
              curves={[
                {
                  label: "JSON UTF-8 + Parse",
                  color: "#FB7185",
                  strokeWidth: 3.6,
                  showMarkers: true,
                  areaFillAlpha: 0.13,
                  points: [
                    [1e4, 4.5e5],
                    [1e5, 4.5e6],
                    [1e6, 4.5e7],
                    [1e7, 4.5e8],
                    [1e8, 4.5e9],
                    [1e9, 6.2e10],
                    [1e10, 7.8e11],
                    [1e11, 9.5e12],
                    [1e12, 1.1e14],
                    [1e13, 9.5e14],
                  ],
                  callouts: [
                    {
                      x: 1e12,
                      y: 1.1e14,
                      label: "110 TB JSON",
                      offset: [-112, -32],
                    },
                    {
                      x: 1e13,
                      y: 9.5e14,
                      label: "950 TB JSON",
                      offset: [-98, 28],
                    },
                  ],
                },
                {
                  label: "Packed Canonical Binary",
                  color: "#38BDF8",
                  strokeWidth: 3.8,
                  showMarkers: true,
                  areaFillAlpha: 0.16,
                  points: [
                    [1e4, 2.8e9],
                    [1e5, 2.8e9],
                    [1e6, 2.82e9],
                    [1e7, 2.97e9],
                    [1e8, 4.5e9],
                    [1e9, 1.98e10],
                    [1e10, 1.73e11],
                    [1e11, 1.7e12],
                    [1e12, 1.7e13],
                    [1e13, 1.7e14],
                  ],
                  callouts: [
                    {
                      x: 1e8,
                      y: 4.5e9,
                      label: "CROSSOVER @ 10^8",
                      color: "#FBBF24",
                      offset: [0, 44],
                    },
                    {
                      x: 1e13,
                      y: 1.7e14,
                      label: "170 TB PACKED (-82%)",
                      offset: [-126, 48],
                    },
                  ],
                },
              ]}
            />
          </FlexBox>

          {/* Blueprint Footer */}
          <FlexBox style={{ width: 1792, gap: 10 }}>
            <ProgressBar
              style={{ width: 1792, height: 6 }}
              progress={interpolate([0, 79], [0, 1])}
              trackColor="#122B4A"
              fillColor="#38BDF8"
              fillColorEnd="#34D399"
              borderRadius={3}
              glow={true}
            />
            <FlexBox
              style={{
                width: "100%",
                flexDirection: "row",
                justifyContent: "space_between",
                alignItems: "center",
              }}
            >
              <Text fontFamily="mono" fontSize={12.5} color="#6490C2">
                vello-motion v1.0  ·  100% HEADLESS VULKAN + TAFFY + SKRIFA + NVENC
              </Text>
              <Text fontFamily="mono" fontSize={12.5} color="#7DD3FC">
                3 SCENES · 180 FRAMES · 6.00s @ 30FPS · ZERO CHROMIUM
              </Text>
            </FlexBox>
          </FlexBox>
        </FlexBox>
      </SceneSlide>
    </Film>
  );
}
