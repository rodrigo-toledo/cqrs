package main

import "testing"

func TestCreateAndQuery(t *testing.T) {
	store := NewInMemoryStore()
	cmd := NewCommandHandler(store)
	qry := NewQueryHandler(store)

	if err := cmd.CreateTask(CreateTaskCmd{ID: "1", Title: "write tests"}); err != nil {
		t.Fatal(err)
	}

	r := qry.GetTask(GetTaskQuery{ID: "1"})
	if r.Err != nil {
		t.Fatal(r.Err)
	}
	if r.Task.Title != "write tests" {
		t.Fatalf("expected 'write tests', got %q", r.Task.Title)
	}
}

func TestDuplicateCreateFails(t *testing.T) {
	store := NewInMemoryStore()
	cmd := NewCommandHandler(store)

	cmd.CreateTask(CreateTaskCmd{ID: "1", Title: "first"})
	err := cmd.CreateTask(CreateTaskCmd{ID: "1", Title: "second"})
	if err == nil {
		t.Fatal("expected error on duplicate create")
	}
}

func TestMarkDone(t *testing.T) {
	store := NewInMemoryStore()
	cmd := NewCommandHandler(store)
	qry := NewQueryHandler(store)

	mustErr(t, cmd.CreateTask(CreateTaskCmd{ID: "1", Title: "test"}))
	mustErr(t, cmd.MarkDone(MarkDoneCmd{ID: "1"}))

	r := qry.GetTask(GetTaskQuery{ID: "1"})
	mustErr(t, r.Err)
	if r.Task.Status != Done {
		t.Fatalf("expected 'done', got %q", r.Task.Status)
	}
}

func TestListTasks(t *testing.T) {
	store := NewInMemoryStore()
	cmd := NewCommandHandler(store)
	qry := NewQueryHandler(store)

	cmd.CreateTask(CreateTaskCmd{ID: "a", Title: "alpha"})
	cmd.CreateTask(CreateTaskCmd{ID: "b", Title: "beta"})

	all := qry.ListTasks(ListTasksQuery{})
	if len(all.Tasks) != 2 {
		t.Fatalf("expected 2 tasks, got %d", len(all.Tasks))
	}
}

func mustErr(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}
