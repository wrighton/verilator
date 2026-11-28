// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A generate condition is a constant expression (IEEE 1800-2023 27.5), which can name a
// parameter only in a package, class or generate block (IEEE 1800-2023 A.8.4)

interface ifc;
  parameter int W = 4;
endinterface

module leaf #(
    parameter int P = 9
);
endmodule

module sub (
    ifc port
);
  if (port.W == 4) begin : g_port  // Interface port parameter, allowed
  end
endmodule

module t;
  localparam int IDX = 2;
  leaf #(.P(22)) one ();
  leaf #(.P(20)) arr[3:2] ();
  ifc i ();
  sub s (.port(i));
  if (one.P == 22) begin : g_one  // Bad
  end
  if (arr[2].P == 20) begin : g_arr  // Bad
  end
  if (arr[IDX].P == 20) begin : g_idx  // Bad
  end
  case (one.P)  // Bad
    22: begin : g_case
    end
    default: ;
  endcase
  for (genvar j = 0; j < one.P; ++j) begin : g_for  // Bad
  end
  if (i.W == 4) begin : g_ifc  // Local interface instance parameter, allowed
  end
endmodule
