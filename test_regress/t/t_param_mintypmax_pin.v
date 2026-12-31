// DESCRIPTION: Verilator: Parameter pins given as min:typ:max
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  sub #(.MTM(10:20:30)) sub20name ();
  sub #(10:20:30) sub20pos ();

  initial begin
    if (sub20pos.MTM != 20) $stop;
    if (sub20name.MTM != 20) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule

module sub #(
    parameter MTM = (1: 2: 3)
) ();
endmodule
