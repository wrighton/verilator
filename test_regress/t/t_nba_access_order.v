// DESCRIPTION: Verilator: Order of accesses in functions, or through class handles, and updates
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

package pkg;
  int updated;
  int overwritten;
  class Access;
    virtual function int get();
      return updated;
    endfunction
    virtual function void poke();
      overwritten = -1;
    endfunction
  endclass
endpackage

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  // Logic reading a variable in a method reads the value before the nonblocking update
  pkg::Access access = new;
  int before_get;
  int after_get;
  always @(posedge clk) before_get <= access.get();
  always @(posedge clk) pkg::updated <= cyc + 1;
  always @(posedge clk) after_get <= access.get();

  // Likewise one a waiting process updates, also read by logic computing longer first
  int waited = 617;
  int waited_odd = 78;
  int by_waited = 1;
  int by_function = 0;
  class Waited;
    function int get();
      return waited;
    endfunction
    function int get_odd();
      return waited_odd;
    endfunction
  endclass
  Waited waited_access = new;
  function automatic int get_by_waited();
    return by_waited;
  endfunction
  initial
    forever begin
      @(posedge clk);
      waited <= 1;
    end
  always @(posedge clk) by_waited <= waited_access.get();
  always @(posedge clk)
    if ((waited_access.get_odd() > 11 ? waited : 0) % 2 == 1) by_function <= get_by_waited();

  // Likewise in a DPI export that a context DPI import calls
  import "DPI-C" context function int c_get_dpi();
  export "DPI-C" function get_dpi;
  int by_dpi;
  function int get_dpi();
    return by_dpi;
  endfunction
  int before_dpi;
  int after_dpi;
  always @(posedge clk) before_dpi <= c_get_dpi();
  always @(posedge clk) by_dpi <= cyc + 1;
  always @(posedge clk) after_dpi <= c_get_dpi();

  // Likewise for a member of an object, read directly, in a method, or by copying the object
  class Item;
    int m_val;
    int m_blocking;
    int m_both;
    function int get();
      return m_val;
    endfunction
    task set(int v);
      m_val <= v;
    endtask
    function void poke();
      m_both = -1;
    endfunction
  endclass
  Item item = new;
  Item same_item = item;
  Item copy;
  int before_member;
  int before_method;
  int after_member;
  int after_method;
  int after_copy;
  always @(posedge clk) before_member <= item.m_val;
  always @(posedge clk) before_method <= item.get();
  always @(posedge clk) same_item.set(cyc + 1);
  always @(posedge clk) after_member <= item.m_val;
  always @(posedge clk) after_method <= item.get();
  always @(posedge clk) begin
    copy = new item;
    after_copy <= copy.m_val;
  end

  // A nonblocking update overwrites blocking assignments of the same time step
  always @(posedge clk) access.poke();
  always @(posedge clk) pkg::overwritten <= cyc + 1;
  always @(posedge clk) access.poke();
  always @(posedge clk) same_item.poke();
  always @(posedge clk) item.m_both <= cyc + 1;
  always @(posedge clk) same_item.m_both = -1;
  int direct;
  always @(posedge clk) direct = -1;
  always @(posedge clk) direct <= cyc + 1;

  // Combinational logic reads what it was updated to, also if run before by another change
  int comb;
  always_comb comb = item.m_val * 2 + item.m_blocking;
  always @(posedge clk) item.m_blocking = cyc * 100;

  always @(negedge clk) begin
    if (cyc > 0) begin
      `checkd(by_waited, cyc == 1 ? 617 : 1);
      `checkd(by_function, cyc == 2 ? 617 : 1);
    end
    if (cyc > 1) begin
      `checkd(before_get, cyc - 1);
      `checkd(after_get, cyc - 1);
      `checkd(before_dpi, cyc - 1);
      `checkd(after_dpi, cyc - 1);
      `checkd(before_member, cyc - 1);
      `checkd(before_method, cyc - 1);
      `checkd(after_member, cyc - 1);
      `checkd(after_method, cyc - 1);
      `checkd(after_copy, cyc - 1);
      `checkd(pkg::overwritten, cyc);
      `checkd(item.m_both, cyc);
      `checkd(direct, cyc);
      `checkd(comb, cyc * 2 + (cyc - 1) * 100);
    end
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
