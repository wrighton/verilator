// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef struct {int a;} ustruct_t;

module t;
  // An index of an integral index type must be numeric (IEEE 1800-2023 11.3)
  ustruct_t ustruct;
  int unpacked[2];
  int queue[$];
  int map[int];
  int value;
  initial begin
    map[ustruct] = 1;
    value = map[unpacked];
    map[queue] = 1;
    value = map.exists(unpacked);
    map.delete(queue);
  end

  // A streaming concatenation is not implicitly cast to the index type (IEEE 1800-2023 11.4.14)
  int byteMap[bit [7:0]];
  logic [15:0] wide;
  logic [3:0] narrow;
  initial begin
    byteMap[{>>{wide}}] = 1;
    value = byteMap[{<<{narrow}}];
    value = byteMap.exists({>>{wide}});
  end

  // An integral index is not implicitly converted to an enum index type (IEEE 1800-2023 6.19.3)
  typedef enum {A, B, C} enum_t;
  typedef enum logic [3:0] {D, E} enum4_t;
  int enumMap[enum_t];
  byte narrowByte;
  int sameInt;
  enum4_t narrowEnum;
  initial begin
    enumMap[narrowByte] = 1;
    value = enumMap.exists(narrowByte);
    enumMap.delete(narrowByte);
    enumMap[sameInt] = 1;
    value = enumMap.exists(sameInt);
    enumMap.delete(sameInt);
    value = enumMap[narrowEnum];
    value = enumMap.exists(narrowEnum);
    enumMap.delete(narrowEnum);
    value = enumMap[1.0];
    value = enumMap.exists(1.0);
    enumMap.delete(1.0);
    // verilator lint_off ENUMVALUE
    value = enumMap.exists(
        // verilator lint_on ENUMVALUE
        2.0);
  end

  // Pattern keys equal once converted to the index type are duplicates (IEEE 1800-2023 10.9.1)
  int uintMap[int unsigned];
  initial uintMap = '{8'shff: 1, 32'hffff_ffff: 2};
endmodule
