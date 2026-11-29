// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Unclocked sequences whose methods infer 16, 64 and 256 distinct clocks, each twice

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define USE2(seq, i) \
  assert property (@(posedge clks[i]) c |-> seq.triggered) else ++fails; \
  assert property (@(posedge clks[i]) c |-> seq.triggered) else ++fails;
// verilog_format: on

module t (
  input clk
);
  int cyc = 0;
  logic [255:0] clks = '0;
  logic a = 0, b = 0, c = 0;
  int fails = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    clks <= {clks[254:0], ~clks[255]};
    if (cyc == 20) $finish;
  end

  sequence s16;
    a ##1 b;
  endsequence
  `USE2(s16, 0) `USE2(s16, 1) `USE2(s16, 2) `USE2(s16, 3)
  `USE2(s16, 4) `USE2(s16, 5) `USE2(s16, 6) `USE2(s16, 7)
  `USE2(s16, 8) `USE2(s16, 9) `USE2(s16, 10) `USE2(s16, 11)
  `USE2(s16, 12) `USE2(s16, 13) `USE2(s16, 14) `USE2(s16, 15)

  sequence s64;
    a ##1 b;
  endsequence
  `USE2(s64, 0) `USE2(s64, 1) `USE2(s64, 2) `USE2(s64, 3)
  `USE2(s64, 4) `USE2(s64, 5) `USE2(s64, 6) `USE2(s64, 7)
  `USE2(s64, 8) `USE2(s64, 9) `USE2(s64, 10) `USE2(s64, 11)
  `USE2(s64, 12) `USE2(s64, 13) `USE2(s64, 14) `USE2(s64, 15)
  `USE2(s64, 16) `USE2(s64, 17) `USE2(s64, 18) `USE2(s64, 19)
  `USE2(s64, 20) `USE2(s64, 21) `USE2(s64, 22) `USE2(s64, 23)
  `USE2(s64, 24) `USE2(s64, 25) `USE2(s64, 26) `USE2(s64, 27)
  `USE2(s64, 28) `USE2(s64, 29) `USE2(s64, 30) `USE2(s64, 31)
  `USE2(s64, 32) `USE2(s64, 33) `USE2(s64, 34) `USE2(s64, 35)
  `USE2(s64, 36) `USE2(s64, 37) `USE2(s64, 38) `USE2(s64, 39)
  `USE2(s64, 40) `USE2(s64, 41) `USE2(s64, 42) `USE2(s64, 43)
  `USE2(s64, 44) `USE2(s64, 45) `USE2(s64, 46) `USE2(s64, 47)
  `USE2(s64, 48) `USE2(s64, 49) `USE2(s64, 50) `USE2(s64, 51)
  `USE2(s64, 52) `USE2(s64, 53) `USE2(s64, 54) `USE2(s64, 55)
  `USE2(s64, 56) `USE2(s64, 57) `USE2(s64, 58) `USE2(s64, 59)
  `USE2(s64, 60) `USE2(s64, 61) `USE2(s64, 62) `USE2(s64, 63)

  sequence s256;
    a ##1 b;
  endsequence
  `USE2(s256, 0) `USE2(s256, 1) `USE2(s256, 2) `USE2(s256, 3)
  `USE2(s256, 4) `USE2(s256, 5) `USE2(s256, 6) `USE2(s256, 7)
  `USE2(s256, 8) `USE2(s256, 9) `USE2(s256, 10) `USE2(s256, 11)
  `USE2(s256, 12) `USE2(s256, 13) `USE2(s256, 14) `USE2(s256, 15)
  `USE2(s256, 16) `USE2(s256, 17) `USE2(s256, 18) `USE2(s256, 19)
  `USE2(s256, 20) `USE2(s256, 21) `USE2(s256, 22) `USE2(s256, 23)
  `USE2(s256, 24) `USE2(s256, 25) `USE2(s256, 26) `USE2(s256, 27)
  `USE2(s256, 28) `USE2(s256, 29) `USE2(s256, 30) `USE2(s256, 31)
  `USE2(s256, 32) `USE2(s256, 33) `USE2(s256, 34) `USE2(s256, 35)
  `USE2(s256, 36) `USE2(s256, 37) `USE2(s256, 38) `USE2(s256, 39)
  `USE2(s256, 40) `USE2(s256, 41) `USE2(s256, 42) `USE2(s256, 43)
  `USE2(s256, 44) `USE2(s256, 45) `USE2(s256, 46) `USE2(s256, 47)
  `USE2(s256, 48) `USE2(s256, 49) `USE2(s256, 50) `USE2(s256, 51)
  `USE2(s256, 52) `USE2(s256, 53) `USE2(s256, 54) `USE2(s256, 55)
  `USE2(s256, 56) `USE2(s256, 57) `USE2(s256, 58) `USE2(s256, 59)
  `USE2(s256, 60) `USE2(s256, 61) `USE2(s256, 62) `USE2(s256, 63)
  `USE2(s256, 64) `USE2(s256, 65) `USE2(s256, 66) `USE2(s256, 67)
  `USE2(s256, 68) `USE2(s256, 69) `USE2(s256, 70) `USE2(s256, 71)
  `USE2(s256, 72) `USE2(s256, 73) `USE2(s256, 74) `USE2(s256, 75)
  `USE2(s256, 76) `USE2(s256, 77) `USE2(s256, 78) `USE2(s256, 79)
  `USE2(s256, 80) `USE2(s256, 81) `USE2(s256, 82) `USE2(s256, 83)
  `USE2(s256, 84) `USE2(s256, 85) `USE2(s256, 86) `USE2(s256, 87)
  `USE2(s256, 88) `USE2(s256, 89) `USE2(s256, 90) `USE2(s256, 91)
  `USE2(s256, 92) `USE2(s256, 93) `USE2(s256, 94) `USE2(s256, 95)
  `USE2(s256, 96) `USE2(s256, 97) `USE2(s256, 98) `USE2(s256, 99)
  `USE2(s256, 100) `USE2(s256, 101) `USE2(s256, 102) `USE2(s256, 103)
  `USE2(s256, 104) `USE2(s256, 105) `USE2(s256, 106) `USE2(s256, 107)
  `USE2(s256, 108) `USE2(s256, 109) `USE2(s256, 110) `USE2(s256, 111)
  `USE2(s256, 112) `USE2(s256, 113) `USE2(s256, 114) `USE2(s256, 115)
  `USE2(s256, 116) `USE2(s256, 117) `USE2(s256, 118) `USE2(s256, 119)
  `USE2(s256, 120) `USE2(s256, 121) `USE2(s256, 122) `USE2(s256, 123)
  `USE2(s256, 124) `USE2(s256, 125) `USE2(s256, 126) `USE2(s256, 127)
  `USE2(s256, 128) `USE2(s256, 129) `USE2(s256, 130) `USE2(s256, 131)
  `USE2(s256, 132) `USE2(s256, 133) `USE2(s256, 134) `USE2(s256, 135)
  `USE2(s256, 136) `USE2(s256, 137) `USE2(s256, 138) `USE2(s256, 139)
  `USE2(s256, 140) `USE2(s256, 141) `USE2(s256, 142) `USE2(s256, 143)
  `USE2(s256, 144) `USE2(s256, 145) `USE2(s256, 146) `USE2(s256, 147)
  `USE2(s256, 148) `USE2(s256, 149) `USE2(s256, 150) `USE2(s256, 151)
  `USE2(s256, 152) `USE2(s256, 153) `USE2(s256, 154) `USE2(s256, 155)
  `USE2(s256, 156) `USE2(s256, 157) `USE2(s256, 158) `USE2(s256, 159)
  `USE2(s256, 160) `USE2(s256, 161) `USE2(s256, 162) `USE2(s256, 163)
  `USE2(s256, 164) `USE2(s256, 165) `USE2(s256, 166) `USE2(s256, 167)
  `USE2(s256, 168) `USE2(s256, 169) `USE2(s256, 170) `USE2(s256, 171)
  `USE2(s256, 172) `USE2(s256, 173) `USE2(s256, 174) `USE2(s256, 175)
  `USE2(s256, 176) `USE2(s256, 177) `USE2(s256, 178) `USE2(s256, 179)
  `USE2(s256, 180) `USE2(s256, 181) `USE2(s256, 182) `USE2(s256, 183)
  `USE2(s256, 184) `USE2(s256, 185) `USE2(s256, 186) `USE2(s256, 187)
  `USE2(s256, 188) `USE2(s256, 189) `USE2(s256, 190) `USE2(s256, 191)
  `USE2(s256, 192) `USE2(s256, 193) `USE2(s256, 194) `USE2(s256, 195)
  `USE2(s256, 196) `USE2(s256, 197) `USE2(s256, 198) `USE2(s256, 199)
  `USE2(s256, 200) `USE2(s256, 201) `USE2(s256, 202) `USE2(s256, 203)
  `USE2(s256, 204) `USE2(s256, 205) `USE2(s256, 206) `USE2(s256, 207)
  `USE2(s256, 208) `USE2(s256, 209) `USE2(s256, 210) `USE2(s256, 211)
  `USE2(s256, 212) `USE2(s256, 213) `USE2(s256, 214) `USE2(s256, 215)
  `USE2(s256, 216) `USE2(s256, 217) `USE2(s256, 218) `USE2(s256, 219)
  `USE2(s256, 220) `USE2(s256, 221) `USE2(s256, 222) `USE2(s256, 223)
  `USE2(s256, 224) `USE2(s256, 225) `USE2(s256, 226) `USE2(s256, 227)
  `USE2(s256, 228) `USE2(s256, 229) `USE2(s256, 230) `USE2(s256, 231)
  `USE2(s256, 232) `USE2(s256, 233) `USE2(s256, 234) `USE2(s256, 235)
  `USE2(s256, 236) `USE2(s256, 237) `USE2(s256, 238) `USE2(s256, 239)
  `USE2(s256, 240) `USE2(s256, 241) `USE2(s256, 242) `USE2(s256, 243)
  `USE2(s256, 244) `USE2(s256, 245) `USE2(s256, 246) `USE2(s256, 247)
  `USE2(s256, 248) `USE2(s256, 249) `USE2(s256, 250) `USE2(s256, 251)
  `USE2(s256, 252) `USE2(s256, 253) `USE2(s256, 254) `USE2(s256, 255)

  final begin
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
  end
endmodule
