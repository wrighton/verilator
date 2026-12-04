// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Hierarchical references in generate blocks not built need not resolve (IEEE 1800-2023 27.5)

module leaf #(
    parameter int W = 1
);
  logic [W-1:0] v;
  task automatic poke(logic [W-1:0] x);
    v = x;
  endtask
  function automatic int peek();
    return int'(v);
  endfunction
endmodule

module sink (
    input int a
);
endmodule

class Getter;
  static function int get();
    return 1;
  endfunction
endclass

module dut #(
    parameter int CFG = 0
);
  if (CFG == 0) begin : gen_cfg0
    leaf #(.W(3)) u_leaf ();
  end else if (CFG == 2) begin : gen_cfg2
    leaf #(.W(5)) u_leaf ();
  end

  int seen;

  // Each branch names a block of its own configuration
  if (CFG == 0) begin : g0
    initial begin
      gen_cfg0.u_leaf.poke(3'h5);
      seen = gen_cfg0.u_leaf.peek();
    end
  end else if (CFG == 2) begin : g2
    initial begin
      gen_cfg2.u_leaf.v = 5'h13;
      seen = int'(gen_cfg2.u_leaf.v);
    end
  end else begin : g_other
    // Not built: none of these names exist
    initial begin
      nosuch.u_leaf.v = 1;
      nosuch.u_leaf.poke(1);
      seen = nosuch.u_leaf.peek() + nosuch.arr[1] + gen_cfg0.u_leaf.nosuchvar;
      gen_cfg0.u_leaf.nosuchtask();
    end
    always @(posedge nosuch.clk) seen <= nosuch.d;
    sink u_sink (.a(nosuch.p));
  end

  // Unnamed generate block not built
  if (CFG == 1) initial seen = nosuch_unnamed.x;

  // Nested generate constructs with branches not built
  if (CFG >= 0) begin : g_outer
    case (CFG)
      0: begin : g_case0
        if (CFG != 0) begin : g_never
          initial nosuch_nested.x = 1;
        end
      end
      2: begin : g_case2
      end
      default: begin : g_case_default
        initial nosuch_default.x = 1;
      end
    endcase
    // No iterations for these configurations
    for (genvar i = 0; i < CFG - 2; ++i) begin : g_loop
      initial nosuch_loop[i].x = 1;
    end
  end

  // Class in a generate block not built, with a parameter type's scope resolved later
  if (CFG == 1) begin : g_class
    class Holder #(
        type T
    );
      static function int get();
        return T::get() + nosuch_class.v + gen_cfg0.u_leaf.nosuch_class_var;
      endfunction
    endclass
    initial seen = Holder#(Getter)::get();
  end
endmodule

module t;
  dut #(.CFG(0)) u_cfg0 ();
  dut #(.CFG(2)) u_cfg2 ();

  initial begin
    #1;
    `checkd(u_cfg0.seen, 5);
    `checkd(u_cfg2.seen, 19);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
