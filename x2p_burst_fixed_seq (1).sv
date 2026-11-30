`ifndef X2P_BURST_FIXED_SEQ_SV
`define X2P_BURST_FIXED_SEQ_SV
class x2p_burst_fixed_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_burst_fixed_seq)
  function new(string name = "x2p_burst_fixed_seq");
    super.new(name);
  endfunction
  protected virtual task run_scenario();
    for (int bytes = 1; bytes <= 8; bytes *= 2)
      for (int beats = 1; beats <= 16; beats++) begin
        bit [31:0] start_addr;
        start_addr = access_addr + bytes * $urandom_range(1024 / bytes - 1, 0);
        write_then_read(start_addr, bytes, FIXED, beats, $urandom, $urandom);
      end
  endtask
endclass
`endif
