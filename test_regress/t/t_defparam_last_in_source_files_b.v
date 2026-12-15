// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Second file of t_defparam_last_in_source_files

module files_d;
  defparam t.x.P = 1;
endmodule

module files_c;
  files_d d ();
  defparam t.x.P = 1;
endmodule
