`ifndef X2P_BURST_WRAP_TEST_SV
`define X2P_BURST_WRAP_TEST_SV

class x2p_burst_wrap_test extends x2p_directed_test_base;
  `uvm_component_utils(x2p_burst_wrap_test)

  function new(string name = "x2p_burst_wrap_test", uvm_component parent = null);
    super.new(name, parent);
    expected_axi = 64;
    expected_apb = 600;
  endfunction

  virtual task run_sequence();
    x2p_burst_wrap_seq seq;
    seq = x2p_burst_wrap_seq::type_id::create("seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);
  endtask
endclass

`endif
