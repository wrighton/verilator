// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Rand member objects whose handles are null, at any depth of a chain of rand member handles:
// the objects present are randomized under their constraints, the null handles are skipped
// (IEEE 1800-2023 18.4)

class Leaf;
  rand int z;
  constraint c_z {z > 1; z < 100;}
endclass

class Mid;
  rand int y;
  rand Leaf leaf;
  constraint c_y {y > 2; y < 100;}
endclass

class Top;
  rand int x;
  rand Mid mid;
  constraint c_x {x > 3; x < 100;}
endclass

module t;
  initial begin
    automatic Top top = new;
    automatic Mid old_mid;
    int ok;
    // No member object
    repeat (10) begin
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.x > 3 && top.x < 100, 1'b1);
    end
    // A member object whose own member handle is null
    top.mid = new;
    repeat (10) begin
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.mid.y > 2 && top.mid.y < 100, 1'b1);
    end
    // The whole chain
    top.mid.leaf = new;
    repeat (10) begin
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.mid.leaf.z > 1 && top.mid.leaf.z < 100, 1'b1);
    end
    // Null again, then another object in its place
    top.mid.leaf = null;
    ok = top.randomize();
    `checkd(ok, 1);
    old_mid = top.mid;
    top.mid = new;
    top.mid.leaf = new;
    old_mid.y = 0;
    repeat (10) begin
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.mid.y > 2 && top.mid.y < 100, 1'b1);
      `checkd(top.mid.leaf.z > 1 && top.mid.leaf.z < 100, 1'b1);
    end
    // The object no longer held is not written
    `checkd(old_mid.y, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
