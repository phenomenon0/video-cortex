/**
 * Chapter 1 Showcase — Declarative React/JSX Scene Definition
 *
 * Demonstrates compiling a Remotion-style JSX scene into deterministic JSON Scene IR
 * via `bridge/tsx_to_ir.mjs` for native headless GPU rendering with `vello-motion`.
 *
 * Visual concept: Vox Editorial Paper header + 3Blue1Brown Dark Vector Stage
 * illustrating exact byte-level JSON (45 B) -> Protobuf (17 B) wire compression:
 *   JSON:     {"label":"WIDGET04","qty":12,"date":20261130}   (45 bytes)
 *   Protobuf: 0A 08 WIDGET04 | 10 0C | 18 8A D2 D4 09         (17 bytes, -62.2%)
 */

import {
  Backdrop,
  ByteStrip,
  Easing,
  FlexBox,
  HighlighterSpan,
  Path,
  ProgressBar,
  Rect,
  Scene,
  Text,
  colorKeyframes,
  h,
  interpolate,
  keyframes,
  spring,
} from "../bridge/dsl.mjs";

function BreakdownCard({ accent, badgeBg, title, stat, body, startFrame }) {
  const lift = spring({
    from: 28,
    to: 0,
    startFrame,
    stiffness: 175,
    damping: 20,
  });
  const op = interpolate([startFrame, startFrame + 14], [0, 1], {
    easing: Easing.easeOutCubic,
  });

  return (
    <FlexBox
      style={{
        flexGrow: 1,
        flexBasis: 0,
        height: 192,
        padding: [18, 22],
        gap: 12,
        justifyContent: "start",
      }}
      fill="#111A2E"
      stroke="#233452"
      strokeWidth={1.5}
      borderRadius={14}
      shadow={{ offsetX: 0, offsetY: 10, blur: 16, color: "#00000066" }}
      opacity={op}
      transform={{ translateY: lift }}
    >
      <Rect
        style={{ width: "100%", height: 4 }}
        fill={accent}
        borderRadius={2}
      />
      <FlexBox
        style={{
          flexDirection: "row",
          justifyContent: "space_between",
          alignItems: "center",
          width: "100%",
        }}
      >
        <Text
          fontFamily="mono"
          fontWeight="bold"
          fontSize={16}
          letterSpacing={0.4}
          color={accent}
        >
          {title}
        </Text>
        <FlexBox
          style={{ padding: [4, 10], alignItems: "center" }}
          fill={badgeBg}
          stroke={accent}
          strokeWidth={1}
          borderRadius={6}
        >
          <Text
            fontFamily="mono"
            fontWeight="semibold"
            fontSize={13}
            color="#F8FAFC"
          >
            {stat}
          </Text>
        </FlexBox>
      </FlexBox>
      <Text
        fontFamily="sans"
        fontWeight="regular"
        fontSize={15.5}
        lineHeight={1.42}
        color="#CBD5E1"
        style={{ width: "100%" }}
      >
        {body}
      </Text>
    </FlexBox>
  );
}

export default function buildChapter1Showcase() {
  // Exact 45-byte JSON tokens: {"label":"WIDGET04","qty":12,"date":20261130}
  const jsonCells = [
    {
      label: "{",
      sublabel: "1B",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 0.9,
      cut: interpolate([42, 54], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: '"label":',
      sublabel: "8B key",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 2.8,
      cut: interpolate([44, 56], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: '"',
      sublabel: "1B",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 0.7,
      cut: interpolate([46, 58], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: "WIDGET04",
      sublabel: "8B str",
      fill: "#0E2F44",
      borderColor: "#38BDF8",
      textColor: "#E0F2FE",
      widthUnits: 3.1,
      highlight: keyframes([
        { frame: 54, value: 0, easing: Easing.easeOutCubic },
        { frame: 66, value: 1, easing: Easing.easeInOutCubic },
        { frame: 96, value: 0.35 },
      ]),
    },
    {
      label: '",',
      sublabel: "2B",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 1.0,
      cut: interpolate([48, 60], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: '"qty":',
      sublabel: "6B key",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 2.3,
      cut: interpolate([50, 62], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: "12",
      sublabel: "2B num",
      fill: "#3B2608",
      borderColor: "#FBBF24",
      textColor: "#FEF3C7",
      widthUnits: 1.1,
      highlight: keyframes([
        { frame: 58, value: 0, easing: Easing.easeOutCubic },
        { frame: 70, value: 1, easing: Easing.easeInOutCubic },
        { frame: 100, value: 0.35 },
      ]),
    },
    {
      label: ",",
      sublabel: "1B",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 0.7,
      cut: interpolate([52, 64], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: '"date":',
      sublabel: "7B key",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 2.5,
      cut: interpolate([54, 66], [0, 1], { easing: Easing.easeOutCubic }),
    },
    {
      label: "20261130",
      sublabel: "8B num",
      fill: "#0A3327",
      borderColor: "#34D399",
      textColor: "#D1FAE5",
      widthUnits: 3.0,
      highlight: keyframes([
        { frame: 62, value: 0, easing: Easing.easeOutCubic },
        { frame: 74, value: 1, easing: Easing.easeInOutCubic },
        { frame: 104, value: 0.35 },
      ]),
    },
    {
      label: "}",
      sublabel: "1B",
      fill: "#2A1620",
      borderColor: "#FB7185",
      textColor: "#FDA4AF",
      widthUnits: 0.9,
      cut: interpolate([56, 68], [0, 1], { easing: Easing.easeOutCubic }),
    },
  ];

  // Exact 17-byte Protobuf wire stream: 0A 08 WIDGET04 | 10 0C | 18 8A D2 D4 09
  const protoCells = [
    {
      label: "0A",
      sublabel: "tag #1",
      fill: "#113A54",
      borderColor: "#38BDF8",
      textColor: "#7DD3FC",
      highlight: keyframes([
        { frame: 82, value: 0, easing: Easing.easeOutCubic },
        { frame: 94, value: 1, easing: Easing.easeInOutCubic },
        { frame: 118, value: 0.25 },
      ]),
    },
    {
      label: "08",
      sublabel: "len=8",
      fill: "#0F3148",
      borderColor: "#38BDF8",
      textColor: "#BAE6FD",
      highlight: keyframes([
        { frame: 86, value: 0, easing: Easing.easeOutCubic },
        { frame: 98, value: 1, easing: Easing.easeInOutCubic },
        { frame: 120, value: 0.2 },
      ]),
    },
    {
      label: "WIDGET04",
      sublabel: "8B utf8",
      fill: "#0B2538",
      borderColor: "#38BDF8",
      textColor: "#F0F9FF",
      widthUnits: 3.1,
      groupGapAfter: true,
      highlight: keyframes([
        { frame: 90, value: 0, easing: Easing.easeOutCubic },
        { frame: 102, value: 0.9, easing: Easing.easeInOutCubic },
        { frame: 126, value: 0.35 },
      ]),
    },
    {
      label: "10",
      sublabel: "tag #2",
      fill: "#4A2E07",
      borderColor: "#FBBF24",
      textColor: "#FDE68A",
      highlight: keyframes([
        { frame: 96, value: 0, easing: Easing.easeOutCubic },
        { frame: 108, value: 1, easing: Easing.easeInOutCubic },
        { frame: 130, value: 0.25 },
      ]),
    },
    {
      label: "0C",
      sublabel: "val=12",
      fill: "#3B2406",
      borderColor: "#FBBF24",
      textColor: "#FEF3C7",
      groupGapAfter: true,
      highlight: keyframes([
        { frame: 100, value: 0, easing: Easing.easeOutCubic },
        { frame: 112, value: 0.95, easing: Easing.easeInOutCubic },
        { frame: 134, value: 0.35 },
      ]),
    },
    {
      label: "18",
      sublabel: "tag #3",
      fill: "#0B3B2D",
      borderColor: "#34D399",
      textColor: "#6EE7B7",
      highlight: keyframes([
        { frame: 108, value: 0, easing: Easing.easeOutCubic },
        { frame: 120, value: 1, easing: Easing.easeInOutCubic },
        { frame: 142, value: 0.3 },
      ]),
    },
    {
      label: "8A",
      sublabel: "b0",
      fill: "#082D22",
      borderColor: "#34D399",
      textColor: "#D1FAE5",
      highlight: keyframes([
        { frame: 112, value: 0, easing: Easing.easeOutCubic },
        { frame: 124, value: 0.95, easing: Easing.easeInOutCubic },
        { frame: 144, value: 0.35 },
      ]),
    },
    {
      label: "D2",
      sublabel: "b1",
      fill: "#082D22",
      borderColor: "#34D399",
      textColor: "#D1FAE5",
      highlight: keyframes([
        { frame: 115, value: 0, easing: Easing.easeOutCubic },
        { frame: 127, value: 0.95, easing: Easing.easeInOutCubic },
        { frame: 146, value: 0.35 },
      ]),
    },
    {
      label: "D4",
      sublabel: "b2",
      fill: "#082D22",
      borderColor: "#34D399",
      textColor: "#D1FAE5",
      highlight: keyframes([
        { frame: 118, value: 0, easing: Easing.easeOutCubic },
        { frame: 130, value: 0.95, easing: Easing.easeInOutCubic },
        { frame: 148, value: 0.35 },
      ]),
    },
    {
      label: "09",
      sublabel: "b3",
      fill: "#082D22",
      borderColor: "#34D399",
      textColor: "#D1FAE5",
      highlight: keyframes([
        { frame: 121, value: 0, easing: Easing.easeOutCubic },
        { frame: 133, value: 1.0, easing: Easing.easeInOutCubic },
        { frame: 149, value: 0.4 },
      ]),
    },
  ];

  const arrowTrim = interpolate([56, 86], [0, 1], {
    easing: Easing.easeOutCubic,
  });

  const protoCardScale = spring({
    from: 0.96,
    to: 1.0,
    startFrame: 66,
    stiffness: 170,
    damping: 20,
  });
  const protoCardOpacity = interpolate([62, 78], [0.22, 1.0], {
    easing: Easing.easeOutCubic,
  });

  return (
    <Scene
      width={1920}
      height={1080}
      fps={30}
      durationFrames={150}
      bgColor="#090E1A"
    >
      {/* WORLD 1: Vox Editorial Paper top band (y: 0..168) */}
      <Backdrop
        type="solid"
        color="#F6F1E7"
        clipRect={{ x: 0, y: 0, width: 1920, height: 168, normalized: false }}
      />
      <Backdrop
        type="dot_grid"
        spacing={24}
        radius={1.15}
        color="#C9BDA6"
        opacity={0.42}
        clipRect={{ x: 0, y: 0, width: 1920, height: 168, normalized: false }}
      />

      {/* WORLD 2: 3Blue1Brown Dark Vector Stage (y: 168..1026) */}
      <Backdrop
        type="radial_gradient"
        center={[0.52, 0.56]}
        radius={0.62}
        stops={[
          { offset: 0.0, color: "#1C3B6E66" },
          { offset: 0.55, color: "#0E1C3633" },
          { offset: 1.0, color: "#090E1A00" },
        ]}
        clipRect={{ x: 0, y: 168, width: 1920, height: 858, normalized: false }}
      />
      <Backdrop
        type="math_grid"
        spacing={72}
        subdivisions={2}
        gridColor="#1E2F4F"
        subGridColor="#142038"
        opacity={0.58}
        showAxes={false}
        clipRect={{ x: 0, y: 168, width: 1920, height: 858, normalized: false }}
      />

      {/* Top Editorial Paper Header */}
      <FlexBox
        id="editorial-header"
        style={{
          width: 1920,
          height: 168,
          flexDirection: "row",
          justifyContent: "space_between",
          alignItems: "center",
          padding: [22, 68],
        }}
      >
        <FlexBox style={{ gap: 10, alignItems: "start" }}>
          <FlexBox
            style={{ flexDirection: "row", alignItems: "center", gap: 14 }}
          >
            <FlexBox
              style={{ padding: [5, 12], alignItems: "center" }}
              fill="#171B24"
              borderRadius={6}
            >
              <Text
                fontFamily="mono"
                fontWeight="bold"
                fontSize={13.5}
                letterSpacing={1.0}
                color="#FFE24A"
              >
                CHAPTER 01  •  WIRE ENCODING
              </Text>
            </FlexBox>
            <Text
              fontFamily="mono"
              fontWeight="medium"
              fontSize={13.5}
              letterSpacing={0.6}
              color="#6B6559"
            >
              VOX EDITORIAL PAPER  ×  3B1B VECTOR STAGE
            </Text>
          </FlexBox>

          <FlexBox
            style={{ flexDirection: "row", alignItems: "center", gap: 10 }}
          >
            <Text
              fontFamily="serif"
              fontWeight="bold"
              fontSize={44}
              color="#151821"
            >
              From Verbose JSON to
            </Text>
            <HighlighterSpan
              text="Compact Protobuf"
              fontFamily="serif"
              fontWeight="bold"
              fontSize={44}
              textColor="#151821"
              highlightColor="#FFE24A"
              progress={interpolate([6, 30], [0, 1], {
                easing: Easing.easeOutCubic,
              })}
              padX={12}
              padY={3}
              skewDeg={-7}
              borderRadius={6}
            />
          </FlexBox>
        </FlexBox>

        {/* Animated Wire Size Counter + Spring Savings Badge */}
        <FlexBox
          style={{ flexDirection: "row", alignItems: "center", gap: 16 }}
        >
          <FlexBox
            style={{
              padding: [12, 22],
              gap: 4,
              alignItems: "center",
              minWidth: 168,
            }}
            fill="#FFFFFF"
            stroke="#1E222B"
            strokeWidth={1.6}
            borderRadius={12}
            shadow={{ offsetX: 0, offsetY: 6, blur: 12, color: "#15182124" }}
          >
            <Text
              fontFamily="mono"
              fontWeight="semibold"
              fontSize={11.5}
              letterSpacing={1.2}
              color="#64748B"
            >
              WIRE PAYLOAD
            </Text>
            <Text
              fontFamily="mono"
              fontWeight="bold"
              fontSize={34}
              color={colorKeyframes([
                { frame: 52, color: "#E11D48", easing: Easing.easeInOutCubic },
                { frame: 94, color: "#059669" },
              ])}
              counter={{
                value: interpolate([52, 92], [45, 17], {
                  easing: Easing.easeInOutCubic,
                }),
                decimals: 0,
                prefix: "",
                suffix: " B",
              }}
            />
          </FlexBox>

          <FlexBox
            style={{
              padding: [14, 22],
              gap: 3,
              alignItems: "center",
            }}
            fill="#059669"
            stroke="#047857"
            strokeWidth={1.5}
            borderRadius={12}
            shadow={{ offsetX: 0, offsetY: 8, blur: 14, color: "#05966944" }}
            opacity={interpolate([72, 79], [0, 1], {
              easing: Easing.easeOutCubic,
            })}
            transform={{
              scale: spring({
                from: 0.2,
                to: 1.0,
                startFrame: 73,
                stiffness: 230,
                damping: 16,
              }),
            }}
          >
            <Text
              fontFamily="mono"
              fontWeight="bold"
              fontSize={26}
              color="#FFFFFF"
            >
              -62.2%
            </Text>
            <Text
              fontFamily="mono"
              fontWeight="semibold"
              fontSize={12}
              letterSpacing={0.8}
              color="#D1FAE5"
            >
              2.65× DENSER
            </Text>
          </FlexBox>
        </FlexBox>
      </FlexBox>

      {/* Crisp Editorial Hairline Divider */}
      <Rect style={{ width: 1920, height: 2 }} fill="#1E293B" />

      {/* Main Dark Vector Stage Container */}
      <FlexBox
        id="vector-stage"
        style={{
          width: 1920,
          height: 856,
          padding: [26, 68, 22, 68],
          justifyContent: "space_between",
          alignItems: "center",
        }}
      >
        {/* TIER 1: Source JSON Payload Card */}
        <FlexBox
          id="json-card"
          style={{
            width: 1784,
            height: 222,
            padding: [18, 28],
            gap: 18,
            justifyContent: "start",
            alignItems: "center",
          }}
          fill="#101828"
          stroke="#253654"
          strokeWidth={1.5}
          borderRadius={16}
          shadow={{ offsetX: 0, offsetY: 14, blur: 22, color: "#00000075" }}
          opacity={interpolate([2, 16], [0, 1], { easing: Easing.easeOutCubic })}
          transform={{
            translateY: spring({
              from: -18,
              to: 0,
              startFrame: 2,
              stiffness: 180,
              damping: 22,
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
              style={{ flexDirection: "row", alignItems: "center", gap: 14 }}
            >
              <FlexBox
                style={{ padding: [4, 10] }}
                fill="#2D1622"
                stroke="#FB7185"
                strokeWidth={1.2}
                borderRadius={6}
              >
                <Text
                  fontFamily="mono"
                  fontWeight="bold"
                  fontSize={13}
                  letterSpacing={0.8}
                  color="#FDA4AF"
                >
                  SOURCE  •  JSON UTF-8
                </Text>
              </FlexBox>
              <Text fontFamily="sans" fontSize={16} color="#94A3B8">
                Plaintext field names, quotes, colons & braces repeat on every message
              </Text>
            </FlexBox>

            <FlexBox
              style={{ padding: [5, 14] }}
              fill="#1E293B"
              stroke="#475569"
              strokeWidth={1}
              borderRadius={8}
            >
              <Text
                fontFamily="mono"
                fontWeight="semibold"
                fontSize={13.5}
                color="#F1F5F9"
              >
                45 BYTES RAW  •  28 B SYNTAX OVERHEAD
              </Text>
            </FlexBox>
          </FlexBox>

          <FlexBox
            style={{
              width: "100%",
              flexGrow: 1,
              justifyContent: "center",
              alignItems: "center",
            }}
          >
            <ByteStrip
              cells={jsonCells}
              cellWidth={54}
              cellHeight={56}
              cellGap={7}
              groupGap={20}
              borderRadius={8}
              fontSize={19}
              sublabelSize={12}
              fontFamily="mono"
              collapseCut={interpolate([66, 94], [0, 1], {
                easing: Easing.easeInOutCubic,
              })}
              showCutSlash={true}
              showDividers={false}
              sublabelColor="#94A3B8"
            />
          </FlexBox>
        </FlexBox>

        {/* TIER 2: 3Blue1Brown Animated Bezier Flow Bridge */}
        <FlexBox
          id="bezier-bridge"
          style={{
            width: 1784,
            height: 86,
            justifyContent: "center",
            alignItems: "center",
          }}
        >
          <Path
            style={{ position: "absolute", left: 0, top: 0 }}
            d="M 774 4 C 774 46, 528 36, 528 80"
            stroke="#38BDF8"
            strokeWidth={3.0}
            trimStart={0}
            trimEnd={arrowTrim}
            arrowEnd={true}
            arrowSize={13}
          />
          <Path
            style={{ position: "absolute", left: 0, top: 0 }}
            d="M 895 4 C 895 42, 886 42, 886 80"
            stroke="#FBBF24"
            strokeWidth={3.0}
            trimStart={0}
            trimEnd={arrowTrim}
            arrowEnd={true}
            arrowSize={13}
          />
          <Path
            style={{ position: "absolute", left: 0, top: 0 }}
            d="M 1012 4 C 1012 46, 1250 36, 1250 80"
            stroke="#34D399"
            strokeWidth={3.0}
            trimStart={0}
            trimEnd={arrowTrim}
            arrowEnd={true}
            arrowSize={13}
          />

          <FlexBox
            style={{ padding: [7, 20], alignItems: "center" }}
            fill="#0C1628"
            stroke="#38BDF8"
            strokeWidth={1.4}
            borderRadius={999}
            shadow={{ offsetX: 0, offsetY: 4, blur: 12, color: "#38BDF833" }}
            opacity={interpolate([54, 70], [0, 1], {
              easing: Easing.easeOutCubic,
            })}
          >
            <Text
              fontFamily="mono"
              fontWeight="bold"
              fontSize={13}
              letterSpacing={1.0}
              color="#7DD3FC"
            >
              SCHEMA TAG + LENGTH PREFIX + BASE-128 VARINT
            </Text>
          </FlexBox>
        </FlexBox>

        {/* TIER 3: Hero Compact Protobuf Binary Wire Stream Card */}
        <FlexBox
          id="protobuf-card"
          style={{
            width: 1784,
            height: 248,
            padding: [20, 28],
            gap: 18,
            justifyContent: "start",
            alignItems: "center",
          }}
          fill="#0D1628"
          stroke={colorKeyframes([
            { frame: 64, color: "#233657", easing: Easing.easeOutCubic },
            { frame: 96, color: "#38BDF8" },
          ])}
          strokeWidth={2.0}
          borderRadius={16}
          shadow={{ offsetX: 0, offsetY: 16, blur: 28, color: "#00000088" }}
          opacity={protoCardOpacity}
          transform={{ scale: protoCardScale }}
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
              style={{ flexDirection: "row", alignItems: "center", gap: 14 }}
            >
              <FlexBox
                style={{ padding: [4, 10] }}
                fill="#0A2B40"
                stroke="#38BDF8"
                strokeWidth={1.2}
                borderRadius={6}
              >
                <Text
                  fontFamily="mono"
                  fontWeight="bold"
                  fontSize={13}
                  letterSpacing={0.8}
                  color="#7DD3FC"
                >
                  TARGET  •  PROTOBUF WIRE STREAM
                </Text>
              </FlexBox>
              <Text fontFamily="sans" fontSize={16} color="#CBD5E1">
                1-byte field tags replace string keys; variable-length integers pack numbers tightly
              </Text>
            </FlexBox>

            <FlexBox
              style={{ padding: [5, 14] }}
              fill="#072B24"
              stroke="#34D399"
              strokeWidth={1.2}
              borderRadius={8}
            >
              <Text
                fontFamily="mono"
                fontWeight="bold"
                fontSize={13.5}
                color="#6EE7B7"
              >
                17 BYTES EXACT  •  0A 08 WIDGET04 | 10 0C | 18 8A D2 D4 09
              </Text>
            </FlexBox>
          </FlexBox>

          <FlexBox
            style={{
              width: "100%",
              flexGrow: 1,
              justifyContent: "center",
              alignItems: "center",
            }}
          >
            <ByteStrip
              cells={protoCells}
              cellWidth={86}
              cellHeight={66}
              cellGap={10}
              groupGap={38}
              borderRadius={10}
              fontSize={23}
              sublabelSize={13}
              fontFamily="mono"
              showDividers={true}
              dividerColor="#475569"
              sublabelColor="#94A3B8"
            />
          </FlexBox>
        </FlexBox>

        {/* TIER 4: 3-Column Taffy Flexbox Wire Breakdown Cards */}
        <FlexBox
          id="breakdown-row"
          style={{
            width: 1784,
            flexDirection: "row",
            gap: 24,
            alignItems: "stretch",
          }}
        >
          <BreakdownCard
            accent="#38BDF8"
            badgeBg="#0B2A3D"
            title="FIELD #1  •  0A 08 WIDGET04"
            stat="10 B vs 19 B"
            body="Tag 0x0A encodes field #1 with wire type 2 (length-delimited), followed by 1-byte length 0x08 and 8 raw UTF-8 bytes."
            startFrame={92}
          />
          <BreakdownCard
            accent="#FBBF24"
            badgeBg="#3D2607"
            title="FIELD #2  •  10 0C"
            stat="2 B vs 9 B"
            body="Tag 0x10 selects field #2 as a varint. Small integer qty = 12 fits in a single binary byte 0x0C with zero ASCII digits."
            startFrame={102}
          />
          <BreakdownCard
            accent="#34D399"
            badgeBg="#073127"
            title="FIELD #3  •  18 8A D2 D4 09"
            stat="5 B vs 15 B"
            body="Tag 0x18 + 4-byte base-128 varint (MSB continuation bits) packs 20261130 into 5 wire bytes — cutting 10 bytes on one field."
            startFrame={112}
          />
        </FlexBox>
      </FlexBox>

      {/* Bottom Hairline Progress Bar + Engine Footer */}
      <FlexBox
        id="footer"
        style={{
          width: 1920,
          height: 54,
          justifyContent: "start",
        }}
        fill="#060A13"
      >
        <ProgressBar
          style={{ width: 1920, height: 4 }}
          progress={interpolate([0, 149], [0, 1], { easing: Easing.linear })}
          trackColor="#152036"
          fillColor="#38BDF8"
          fillColorEnd="#34D399"
          borderRadius={0}
          glow={true}
        />
        <FlexBox
          style={{
            width: 1920,
            height: 50,
            flexDirection: "row",
            justifyContent: "space_between",
            alignItems: "center",
            padding: [0, 68],
          }}
        >
          <Text
            fontFamily="mono"
            fontWeight="semibold"
            fontSize={13}
            letterSpacing={0.8}
            color="#64748B"
          >
            VELLO-MOTION  •  HEADLESS RUST GPU ENGINE (WGPU VULKAN + TAFFY + SKRIFA)
          </Text>
          <Text
            fontFamily="mono"
            fontWeight="semibold"
            fontSize={13}
            letterSpacing={0.8}
            color="#94A3B8"
          >
            1920×1080  •  30 FPS  •  150 FRAMES  •  DIRECT H264_NVENC PIPE
          </Text>
        </FlexBox>
      </FlexBox>
    </Scene>
  );
}
