// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Test unique constraint on explicit array element subsets (IEEE 18.5.9).
// bit [3:0] keeps the value space small so collisions are near-certain
// without proper constraint enforcement.

class UniqueElemSubset;
  rand bit [3:0] arr[10];

  constraint unique_subset_con {unique {arr[2], arr[3], arr[4], arr[5], arr[6]};}

  function new();
  endfunction

  function bit check_unique();
    for (int i = 2; i <= 6; i++) begin
      for (int j = i + 1; j <= 6; j++) begin
        if (arr[i] == arr[j]) return 0;
      end
    end
    return 1;
  endfunction
endclass

class UniqueElemFour;
  rand bit [3:0] data[8];

  constraint unique_data_con {unique {data[1], data[2], data[3], data[4]};}

  function new();
  endfunction

  function bit check_unique();
    for (int i = 1; i <= 4; i++) begin
      for (int j = i + 1; j <= 4; j++) begin
        if (data[i] == data[j]) return 0;
      end
    end
    return 1;
  endfunction
endclass

class UniqueElemSingle;
  rand bit [3:0] val[4];

  constraint unique_single_con {unique {val[0]};}

  function new();
  endfunction
endclass

// Singular members are distinct from the elements of the arrays named with them
class UniqueElemMixed;
  rand bit [2:0] v;
  rand bit [2:0] w;
  rand bit [2:0] f[5];
  rand bit [2:0] d[];
  rand bit [2:0] q[$];

  constraint sizes_con {d.size() == 3; q.size() == 2;}
  constraint mixed_con {
    unique {v, w, f};
    unique {v, d};
    unique {w, q};
  }

  function bit check_unique();
    foreach (f[i]) if (f[i] == v || f[i] == w) return 0;
    foreach (d[i]) if (d[i] == v) return 0;
    foreach (q[i]) if (q[i] == w) return 0;
    return v != w;
  endfunction
endclass

// A packed array is a singular member, distinct from the elements of an unpacked array
class UniqueElemPacked;
  rand bit [1:0][1:0] pk;
  rand bit [3:0] arr[6];
  constraint uniq_con {unique {pk, arr};}

  function bit check_unique();
    foreach (arr[i]) if (arr[i] == pk) return 0;
    return 1;
  endfunction
endclass

// An element is also a member as an element of its array, so is never distinct from itself
class UniqueElemOfArray;
  rand bit [3:0] d[];
  constraint sizes_con {d.size() == 3;}
  constraint self_con {unique {d[1], d};}
endclass

module t;
  UniqueElemSubset ues;
  UniqueElemFour uef;
  UniqueElemSingle uesgl;

  initial begin
    int randomize_result;
    ues = new();
    repeat (20) begin
      randomize_result = ues.randomize();
      `checkd(randomize_result, 1);
      `checkd(ues.check_unique(), 1);
    end

    uef = new();
    repeat (20) begin
      randomize_result = uef.randomize();
      `checkd(randomize_result, 1);
      `checkd(uef.check_unique(), 1);
    end

    uesgl = new();
    repeat (5) begin
      randomize_result = uesgl.randomize();
      `checkd(randomize_result, 1);
    end

    begin
      automatic UniqueElemMixed uem = new;
      repeat (20) begin
        randomize_result = uem.randomize();
        `checkd(randomize_result, 1);
        `checkd(uem.check_unique(), 1);
      end
    end

    begin
      automatic UniqueElemPacked uep = new;
      repeat (20) begin
        randomize_result = uep.randomize();
        `checkd(randomize_result, 1);
        `checkd(uep.check_unique(), 1);
      end
    end

    begin
      automatic UniqueElemOfArray ueoa = new;
      randomize_result = ueoa.randomize();
      `checkd(randomize_result, 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
