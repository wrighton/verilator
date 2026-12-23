// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// In a generate loop
module child;
  initial #1 disable b_loop;
endmodule

// In a module above, with another one above that
module child_levels;
  initial #1 disable b_levels;
endmodule

module level;
  initial begin : b_levels
    #2;
  end
  child_levels u_child ();
endmodule

// In a module above, whose name the module hides
module child_hides;
  int hidden = 0;
  initial #1 disable b_hidden;
endmodule

module hidden;
  initial begin : b_hidden
    #2;
  end
  child_hides u_child ();
endmodule

// In two modules above, of which only one may find the block executing
module child_mixed;
  initial #1 disable b_mixed;
endmodule

module slow;
  initial begin : b_mixed
    #2;
  end
  child_mixed u_child ();
endmodule

module fast;
  int n = 0;
  initial begin : b_mixed
    ++n;
  end
  child_mixed u_child ();
endmodule

module t;
  slow u_slow ();
  fast u_fast ();
  for (genvar i = 0; i < 2; ++i) begin : g
    initial begin : b_loop
      #2;
    end
    child u_child ();
  end
  initial begin : b_levels
    #2;
  end
  level u_level ();
  child_levels u_child_levels ();
  hidden u_hidden ();
endmodule
