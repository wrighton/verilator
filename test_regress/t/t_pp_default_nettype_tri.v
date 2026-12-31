// DESCRIPTION: Verilator: `default_nettype tri
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`default_nettype tri

module t;
  // verilator lint_off IMPLICIT
  assign implicit_net = 1'b1;  // An implicit net of type tri
  // verilator lint_on IMPLICIT

  initial begin
    #1;
    if (implicit_net !== 1'b1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

`default_nettype wire
