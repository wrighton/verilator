// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  wire [1:0] a;
  wire [1:0] b  /*verilator forceable*/;  // Unsupported: Forced from outside
  alias a = {b[0], b[1]};
  assign b = 2'b01;

  wire [3:0] c;
  wire [7:0] #5 d;  // Unsupported: Net delay
  alias d[7:4] = c;
  assign d = 8'h12;

  wire [3:0] e;
  wire [3:0] f;
  alias e = {f[0], f[1], f[2], f[3]};
  assign e = 4'h2;
  initial begin
    force f = 4'h1;  // Unsupported: Joined to parts of e
    release f[1:0];  // Unsupported: Joined to parts of e
  end
endmodule
