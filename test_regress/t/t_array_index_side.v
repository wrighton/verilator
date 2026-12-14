// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Cls;
  int m_index;

  function automatic int get_index();
    int rtn;
    rtn = m_index;
    ++m_index;
`ifdef VERILATOR
    return $c(rtn);  // Avoid optimizations
`else
    return rtn;
`endif
  endfunction
endclass

module t;

  Cls cls;
  int array[10];

  initial begin
    cls = new;
    // Common UVM construct 'id_cnt[get_id()]++;'
    // Properly avoid/handle SIDEEFF warnings
    cls.m_index = 5;
    array[5] = 50;
    array[6] = 60;
    array[7] = 70;
    array[8] = 80;

    array[cls.get_index()]++;
    `checkd(array[5], 51);
    array[cls.get_index()]++;
    `checkd(array[6], 61);

    ++array[cls.get_index()];
    `checkd(array[7], 71);
    ++array[cls.get_index()];
    `checkd(array[8], 81);

    begin : cast_index
      // A cast index or position is evaluated once
      typedef int idx_t;
      int assoc[int];
      int queue[$];
      bit [31:0] parts[int];
      cls.m_index = 2;
      assoc[2] = 20;
      assoc[3] = 30;
      assoc[4] = 40;
      assoc[32'(cls.get_index())] += 5;
      `checkd(cls.m_index, 3);
      `checkd(assoc[2], 25);
      assoc[int'(cls.get_index())]++;
      `checkd(cls.m_index, 4);
      `checkd(assoc[3], 31);
      --assoc[idx_t'(cls.get_index())];
      `checkd(cls.m_index, 5);
      `checkd(assoc[4], 39);
      queue = '{0, 1, 2, 3, 4, 5, 6};
      queue[int'(cls.get_index())] -= 1;
      `checkd(cls.m_index, 6);
      `checkd(queue[5], 4);
      parts[0] = 32'h0;
      cls.m_index = 3;
      parts[0][5'(cls.get_index())] ^= 1'b1;
      `checkd(cls.m_index, 4);
      `checkd(parts[0], 32'h8);
      cls.m_index = 2;
      assoc[const'(cls.get_index())] += 1;
      `checkd(cls.m_index, 3);
      `checkd(assoc[2], 26);
      assoc[const'(cls.get_index())]++;
      `checkd(cls.m_index, 4);
      `checkd(assoc[3], 32);
      assoc[int'(const'(cls.get_index()))] += 1;
      `checkd(cls.m_index, 5);
      `checkd(assoc[4], 40);
      assoc[const'(int'(cls.get_index()))] += 1;
      `checkd(cls.m_index, 6);
      `checkd(assoc[5], 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
