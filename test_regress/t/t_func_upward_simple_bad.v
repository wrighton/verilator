// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A simple name is looked for in the modules above, not in their other instances
// (IEEE 1800-2023 23.8)
module sibling;
  task automatic put();
  endtask
endmodule
module caller;
  initial put();
endmodule
module holder;
  sibling s ();
  caller c ();
endmodule

// The name found above stops the search, though not a task (IEEE 1800-2023 23.8)
module var_leaf;
  initial var_hidden();
endmodule
module var_mid;
  int var_hidden;
  var_leaf l ();
endmodule
module var_top;
  task automatic var_hidden();
  endtask
  var_mid m ();
endmodule

module t;
  holder h ();
  var_top v ();
endmodule
