// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  // An assignment pattern without a type takes the target's element type, so is not an
  // element of an array of other elements beside it
  initial begin
    shortint sq[$];
    int q[$];
    bit s;
    bit s2;
    q = {s ? sq : '{default: 1'b1}};
    q = {s ? sq : (s2 ? '{default: 1'b1} : '{0: 1'b1, default: 1'b0})};
  end

  initial begin
    logic [6:0] q7[$];
    logic [7:0] r[$];
    bit s;
    r = {s ? q7 : '{7: 1'b1, default: 1'b0}};
    r = {s ? q7 : (s ? '{7: 1'b1, default: 1'b0} : 8'h40)};
  end

  // Nor of an enum array, as an enum is assigned only its own type (IEEE 1800-2023 6.19.3)
  typedef enum logic [0:0] {ZERO = 1'b0} e_t;
  initial begin
    e_t eq[];
    logic [0:0] r[$];
    bit s;
    r = {s ? eq : '{default: 1'b1}};
  end

  // A streaming concatenation as an operand of a conditional item (IEEE 1800-2023 11.4.14)
  initial begin
    logic [15:0] q[$];
    logic [15:0] d[];
    logic [15:0] r[$];
    logic [15:0] rd[];
    logic [15:0] rf[2];
    byte v[2];
    logic [15:0] p;
    bit s;
    r = {s ? q : {<<8{v}}};
    r = {s ? q : {>>{v}}};
    rd = {s ? d : {<<8{v}}};
    rf = {s ? q : {<<8{v}}, 16'h9};
    r = {s ? q : {<<8{p}}};
    r = {s ? {>>{p}} : q};
  end
endmodule
