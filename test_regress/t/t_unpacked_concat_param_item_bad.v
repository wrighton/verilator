// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Rows of another type than those of the element, with a range in the other direction, are not
// equivalent (IEEE 1800-2023 6.22.2)
module sub #(
    parameter int P[$][][1:0] = '{'{'{1, 2}}}
);
endmodule

module t;
  typedef enum int {
    ONE = 1,
    TWO = 2
  } en_t;
  localparam byte BYTES[$][0:1] = '{'{1, 2}};
  localparam en_t ENUMS[$][0:1] = '{'{ONE, TWO}};
  sub #(.P('{BYTES})) u_bytes ();
  sub #(.P('{ENUMS})) u_enums ();
  localparam int P_BYTES[$][1:0] = {BYTES};
  localparam int P_ENUMS[$][1:0] = {ENUMS};
  localparam int unsigned BY_KEY[int][0:1] = '{5: '{1, 2}};
  localparam int unsigned BY_ANY[*] [0:1] = '{5: '{1, 2}};
  localparam int P_BY_KEY[$][1:0] = {BY_KEY};
  localparam int P_BY_ANY[][1:0] = {BY_ANY};
  localparam int P_NESTED[2][$][1:0] = '{{BYTES}, {ENUMS}};
endmodule
