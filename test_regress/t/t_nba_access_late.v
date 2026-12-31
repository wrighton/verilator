// DESCRIPTION: Verilator: Order of accesses and nonblocking updates in processes running late
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)

// A process that also updates 'late', which the slow process below reads, so must run before
`define LATE(statement) \
  int late; \
  always @(posedge clk) begin \
    statement; \
    if (cyc[0]) late <= cyc * 5; \
  end
`define CHECK_READ(got) always @(negedge clk) if (cyc > 0) `checkd(got, cyc - 1)
// verilog_format: on

interface ifc;
  int val;
  function int get();
    return val;
  endfunction
  function void set(int v);
    val = v;
  endfunction
endinterface

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  // A blocking assignment is overwritten by the update of the same time step
  if (1) begin : write_itself
    int val;
    always @(posedge clk) val <= cyc + 1;
    `LATE(val = -1)
    always @(negedge clk) `checkd(val, cyc);
  end

  if (1) begin : write_virtual
    int val;
    always @(posedge clk) val <= cyc + 1;
    class Base;
      virtual function void set(int v);
      endfunction
    endclass
    class Derived extends Base;
      virtual function void set(int v);
        val = v;
      endfunction
    endclass
    Derived obj = new;
    Base base = obj;
    `LATE(base.set(-1))
    always @(negedge clk) `checkd(val, cyc);
  end

  if (1) begin : write_member
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    `LATE(same.m_val = -1)
    always @(negedge clk) `checkd(item.m_val, cyc);
  end

  if (1) begin : write_method
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    `LATE(same.set(-1))
    always @(negedge clk) `checkd(item.m_val, cyc);
  end

  if (1) begin : write_virt_iface
    ifc u_ifc ();
    virtual ifc v_ifc = u_ifc;
    always @(posedge clk) u_ifc.val <= cyc + 1;
    `LATE(v_ifc.set(-1))
    always @(negedge clk) `checkd(u_ifc.val, cyc);
  end

  // A read gets the value from before the update
  if (1) begin : read_virtual
    int val;
    always @(posedge clk) val <= cyc + 1;
    class Base;
      virtual function int get();
        return -1;
      endfunction
    endclass
    class Derived extends Base;
      virtual function int get();
        return val;
      endfunction
    endclass
    Derived obj = new;
    Base base = obj;
    int seen;
    `LATE(seen <= base.get())
    `CHECK_READ(seen);
  end

  if (1) begin : read_nested
    int val;
    always @(posedge clk) val <= cyc + 1;
    class Nested;
      static function int read();
        return val;
      endfunction
      function int get();
        return read();
      endfunction
    endclass
    Nested obj = new;
    int seen;
    `LATE(seen <= obj.get())
    `CHECK_READ(seen);
  end

  if (1) begin : read_comb
    int val;
    int comb;
    always @(posedge clk) val <= cyc + 1;
    always_comb begin
      comb = val * 3;
      for (int i = 0; i < 4; ++i) if (comb[i]) comb = comb ^ (i * 16);
    end
    class Reader;
      virtual function int get();
        return comb;
      endfunction
    endclass
    Reader obj = new;
    int seen;
    `LATE(seen <= obj.get())
    int comb_before;
    always @(posedge clk) comb_before <= comb;
    always @(negedge clk) if (cyc > 0) `checkd(seen, comb_before);
  end

  if (1) begin : read_iface
    ifc u_ifc ();
    always @(posedge clk) u_ifc.val <= cyc + 1;
    class Reader;
      virtual function int get();
        return u_ifc.get();
      endfunction
    endclass
    Reader obj = new;
    int seen;
    `LATE(seen <= obj.get())
    `CHECK_READ(seen);
  end

  if (1) begin : read_virt_iface
    ifc u_ifc ();
    virtual ifc v_ifc = u_ifc;
    always @(posedge clk) u_ifc.val <= cyc + 1;
    int seen;
    `LATE(seen <= v_ifc.get())
    `CHECK_READ(seen);
  end

  if (1) begin : read_member
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    int seen;
    `LATE(seen <= same.m_val)
    `CHECK_READ(seen);
  end

  if (1) begin : read_method
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    int seen;
    `LATE(seen <= same.get())
    `CHECK_READ(seen);
  end

  if (1) begin : read_function
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    int seen;
    function automatic int get(int n);
      if (n > 0) return get(n - 1);
      return same.m_val;
    endfunction
    `LATE(seen <= get(1))
    `CHECK_READ(seen);
  end

  if (1) begin : read_copy
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    Item copy = new;
    `LATE(copy = new item)
    `CHECK_READ(copy.m_val);
  end

  if (1) begin : read_copy_in_method
    class Item;
      int m_val;
      function int get();
        return m_val;
      endfunction
      function void set(int v);
        m_val = v;
      endfunction
    endclass
    Item item = new;
    Item same = item;
    always @(posedge clk) item.m_val <= cyc + 1;
    class Copier;
      Item m_copy = new;
      function void copy(Item from);
        m_copy = new from;
      endfunction
    endclass
    Copier obj = new;
    `LATE(obj.copy(item))
    `CHECK_READ(obj.m_copy.m_val);
  end

  int slow = 0;
  always @(posedge clk) begin
    int read;
    read = write_itself.late
        ^ write_virtual.late
        ^ write_member.late
        ^ write_method.late
        ^ write_virt_iface.late
        ^ read_virtual.late
        ^ read_nested.late
        ^ read_comb.late
        ^ read_iface.late
        ^ read_virt_iface.late
        ^ read_member.late
        ^ read_method.late
        ^ read_function.late
        ^ read_copy.late
        ^ read_copy_in_method.late;
    for (int i = 0; i < 100000; ++i) slow = (slow ^ read) * 32'sd1103515245 + i;
  end

  always @(negedge clk) begin
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
