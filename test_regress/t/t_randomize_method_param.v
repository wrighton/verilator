// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

package uvm_pkg;

  virtual class uvm_sequence #(
      type REQ = int
  );
  endclass

  class uvm_sequence_library #(
      type REQ = int
  ) extends uvm_sequence #(REQ);
    rand bit [15:0] m_rand;
    randc bit [15:0] m_randc;
    task body();
      if (0 == randomize(m_rand)) begin
      end
      if (0 == randomize(m_randc)) begin
      end
    endtask
    // Randomizations in the arguments of a call of a method
    static function int chk(int v);
      return v;
    endfunction
    function int nested();
      return chk(randomize(m_rand)) + chk(this.randomize());
    endfunction
  endclass
endpackage

module t;
  import uvm_pkg::*;

  class t1 extends uvm_sequence_library;
  endclass

  class t2 extends uvm_sequence_library #(byte);
  endclass

  initial begin
    t1 c;
    t2 d;
    c = new;
    d = new;
    repeat (5) begin
      if (c.nested() != 2) $stop;
      if (d.nested() != 2) $stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
