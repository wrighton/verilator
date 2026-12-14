// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A streaming concatenation is not implicitly cast to a queue's element type
// (IEEE 1800-2023 11.4.14)
module t;
  bit [7:0] q[$];
  int iq[$];
  logic [15:0] wide;
  initial begin
    q.push_back({>>{wide}});
    q.push_front({<<{wide}});
    q.insert(0, {>>{wide}});
    iq.push_back({>>{wide}});
  end

  // A value pushed onto a queue of an integral type must be numeric (IEEE 1800-2023 11.3)
  typedef struct {int a;} ustruct_t;
  int unpacked[2];
  int queue[$];
  ustruct_t ustruct;
  initial begin
    iq.push_back(unpacked);
    iq.push_front(queue);
    iq.insert(0, ustruct);
  end

  // An integral value is not implicitly converted to an enum element type (IEEE 1800-2023 6.19.3)
  typedef enum {A, B, C} enum_t;
  enum_t eq[$];
  byte narrowByte;
  initial begin
    eq.push_back(narrowByte);
    eq.push_front(narrowByte);
    eq.insert(0, narrowByte);
    eq.push_back(42.0);
    eq.push_front(42.0);
    eq.insert(0, 42.0);
  end
endmodule
